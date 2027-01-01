import AppKit

enum SideEdge { case left, right, bottom }

/// How much of a side bar comes out of the phone. Nothing while the pointer is away from the edge;
/// then more and more, in a straight line, until the edge. Outside, it stays out under the pointer.
func sideBarShown(_ edge: SideEdge, phone: NSRect, pointer: NSPoint) -> Double {
    let aside = max(phone.minX - pointer.x, pointer.x - phone.maxX, 0)
    let above = max(phone.minY - pointer.y, pointer.y - phone.maxY, 0)
    // Out of the edge, or negative inside the phone; and beyond its two ends
    let (out, beyond) = switch edge {
    case .left: (phone.minX - pointer.x, above)
    case .right: (pointer.x - phone.maxX, above)
    case .bottom: (phone.minY - pointer.y, aside)
    }
    let distance = max(-out, out - SideBar.wide, 0) + beyond
    return SideBar.wide * max(0, 1 - distance / SideBar.reach)
}

/// Where a side bar is: behind the phone, with `shown` outside it. Along its edge it follows the
/// pointer, kept on the phone. Its window is always wide, so it comes out from behind the phone.
func sideBarFrame(_ edge: SideEdge, phone: NSRect, shown: Double, pointer: NSPoint) -> NSRect {
    let half = SideBar.length / 2
    switch edge {
    case .left, .right:
        let y = min(max(pointer.y, phone.minY + half), phone.maxY - half)
        return NSRect(
            x: edge == .left ? phone.minX - shown : phone.maxX - SideBar.wide + shown,
            y: y - half, width: SideBar.wide, height: SideBar.length)
    case .bottom:
        let x = min(max(pointer.x, phone.minX + half), phone.maxX - half)
        return NSRect(x: x - half, y: phone.minY - shown, width: SideBar.length, height: SideBar.wide)
    }
}

/// One key behind an edge of the phone, for who goes to that edge looking for it
final class SideBar: NSWindow {
    static let wide = 48.0, length = 104.0, reach = 60.0

    private unowned let phoneWindow: NSWindow
    private let edge: SideEdge
    private let key: KeyView
    private var monitors: [Any] = []

    init(above phoneWindow: NSWindow, edge: SideEdge, icon: NSImage?, label: String, press: @escaping () -> Void) {
        self.phoneWindow = phoneWindow
        self.edge = edge
        key = KeyView(icon: icon, label: label, press: press)
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        contentView = key
        NotificationCenter.default.addObserver(
            self, selector: #selector(followPointer), name: NSWindow.didResizeNotification, object: phoneWindow)
    }

    func show() {
        guard phoneWindow.isVisible, !phoneWindow.isMiniaturized, !phoneWindow.styleMask.contains(.fullScreen) else { return }
        followPointer()
        if parent == nil { phoneWindow.addChildWindow(self, ordered: .below) } // behind the phone
        guard monitors.isEmpty else { return }
        // Every move of the pointer, over the other apps and over this one, and when it leaves this one
        let others = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.followPointer() }
        let own = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseExited]) { [weak self] event in
            self?.followPointer()
            return event
        }
        monitors = [others, own].compactMap { $0 }
    }

    func hide() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        phoneWindow.removeChildWindow(self)
        orderOut(nil)
    }

    @objc private func followPointer() { follow(NSEvent.mouseLocation) }

    func follow(_ pointer: NSPoint) {
        let phone = phoneWindow.frame
        let shown = sideBarShown(edge, phone: phone, pointer: pointer)
        let target = sideBarFrame(edge, phone: phone, shown: shown, pointer: pointer)
        key.hovered = target.contains(pointer) && !phone.contains(pointer)
        alphaValue = shown > 0 ? 1 : 0 // or it would peek out of the round corners of the phone
        if shown > 0 { setFrame(target, display: true) }
    }
}

/// The whole bar is the key, easy to hit; the disc with the icon shows its state
final class KeyView: NSVisualEffectView {
    private let disc = CALayer()
    private let press: () -> Void

    var hovered = false { didSet { if hovered != oldValue { showState() } } }
    private var pressed = false { didSet { if pressed != oldValue { showState() } } }

    init(icon: NSImage?, label: String, press: @escaping () -> Void) {
        self.press = press
        super.init(frame: .zero)
        material = .hudWindow
        state = .active
        appearance = NSAppearance(named: .darkAqua) // the icon is white
        wantsLayer = true
        layer?.cornerRadius = 10 // as the title bar
        layer?.cornerCurve = .continuous

        icon?.size = NSSize(width: 22, height: 22)
        disc.bounds = CGRect(x: 0, y: 0, width: 34, height: 34)
        disc.cornerRadius = 17
        disc.contentsGravity = .center
        disc.contentsScale = 4 // sharp when it grows
        disc.contents = icon?.layerContents(forContentsScale: disc.contentsScale)
        disc.zPosition = 1 // over the material
        layer?.addSublayer(disc)
        showState()

        toolTip = label
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        // Without it, macOS does not tell this app about the moves over the bar
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Lighter and larger under the pointer, then pushed in by the click
    private func showState() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        disc.backgroundColor = CGColor(gray: 1, alpha: pressed ? 0.55 : hovered ? 0.38 : 0.14)
        let scale = pressed ? 1.08 : hovered ? 1.22 : 1
        disc.transform = CATransform3DMakeScale(scale, scale, 1)
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    // As every button of macOS: it acts on release, and leaving it before cancels the click
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } // without activating the app first
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseDragged(with event: NSEvent) { pressed = isOver(event) }
    override func mouseUp(with event: NSEvent) {
        pressed = false
        if isOver(event) { press() }
    }

    private func isOver(_ event: NSEvent) -> Bool { bounds.contains(convert(event.locationInWindow, from: nil)) }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}
