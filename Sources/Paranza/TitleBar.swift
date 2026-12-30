import AppKit

/// The phone fills its window, so the title and the buttons float above it, only when the
/// pointer reaches the top of the phone. Drag this bar to move the phone.
final class TitleBar: NSWindow {
    private static let height = 32.0
    private static let gap = 4.0

    private unowned let phoneWindow: NSWindow
    private var topEdge: NSTrackingArea?
    private var grab: NSPoint?

    /// Always visible, for example until the phone is connected
    var pinned = true {
        didSet { if pinned { show() } else { hideSoon() } }
    }

    init(above phoneWindow: NSWindow) {
        self.phoneWindow = phoneWindow
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        let bar = BarView()
        bar.material = .titlebar
        bar.state = .active
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 10
        contentView = bar
        bar.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))

        let title = NSTextField(labelWithString: "")
        title.font = .titleBarFont(ofSize: 0)
        title.lineBreakMode = .byTruncatingTail
        title.bind(.value, to: phoneWindow, withKeyPath: "title")
        let mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        let close = NSWindow.standardWindowButton(.closeButton, for: mask)!
        close.target = phoneWindow
        close.action = #selector(NSWindow.close)
        let minimize = NSWindow.standardWindowButton(.miniaturizeButton, for: mask)!
        minimize.target = self
        minimize.action = #selector(minimizePhone)
        for view in [close, minimize, title] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
            view.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            minimize.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: 6),
            title.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: minimize.trailingAnchor, constant: 8),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(phoneResized), name: NSWindow.didResizeNotification, object: phoneWindow)
        phoneResized()
    }

    func show() {
        guard phoneWindow.isVisible, !phoneWindow.isMiniaturized else { return }
        place()
        if parent == nil { phoneWindow.addChildWindow(self, ordered: .above) } // moves with the phone
    }

    func hide() {
        phoneWindow.removeChildWindow(self)
        orderOut(nil)
    }

    private func hideSoon() {
        // Leave the time to go from the phone to the bar
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            let phone = phoneWindow.frame
            let edge = NSRect(x: phone.minX, y: phone.maxY - Self.height, width: phone.width, height: Self.height)
            let near = frame.union(edge).contains(NSEvent.mouseLocation)
            if !pinned, grab == nil, !near { hide() }
        }
    }

    private func place() {
        let phone = phoneWindow.frame
        // Without room above, cover the top of the phone rather than being unreachable
        let top = (phoneWindow.screen ?? .main)?.visibleFrame.maxY ?? .infinity
        let y = min(phone.maxY + Self.gap, top - Self.height)
        setFrame(NSRect(x: phone.minX, y: y, width: phone.width, height: Self.height), display: true)
    }

    @objc private func phoneResized() {
        guard let view = phoneWindow.contentView else { return }
        if let topEdge { view.removeTrackingArea(topEdge) }
        let edge = NSRect(x: 0, y: view.bounds.maxY - Self.height, width: view.bounds.width, height: Self.height)
        topEdge = NSTrackingArea(rect: edge, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        view.addTrackingArea(topEdge!)
        if isVisible { place() }
    }

    @objc private func minimizePhone() {
        hide()
        phoneWindow.miniaturize(nil)
    }

    override func mouseEntered(with event: NSEvent) { show() }
    override func mouseExited(with event: NSEvent) { hideSoon() }

    override func mouseDown(with event: NSEvent) {
        let (mouse, origin) = (NSEvent.mouseLocation, phoneWindow.frame.origin)
        grab = NSPoint(x: mouse.x - origin.x, y: mouse.y - origin.y)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grab else { return }
        let mouse = NSEvent.mouseLocation
        phoneWindow.setFrameOrigin(NSPoint(x: mouse.x - grab.x, y: mouse.y - grab.y))
    }

    override func mouseUp(with event: NSEvent) {
        grab = nil
        place()
        hideSoon()
    }
}

/// The whole bar can be dragged, except its buttons, and without activating the app first
private final class BarView: NSVisualEffectView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view is NSButton ? view : view == nil ? nil : self
    }
}
