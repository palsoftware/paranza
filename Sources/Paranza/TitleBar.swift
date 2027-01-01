// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// The phone fills its window, so the title and the buttons float above it, only when the
/// pointer reaches the top of the phone. Drag this bar to move the phone.
final class TitleBar: NSWindow {
    private static let height = 32.0
    private static let gap = 4.0

    private unowned let phoneWindow: NSWindow
    private var topEdge: NSTrackingArea?
    private var grab: NSPoint?
    private let display = NSButton(image: NSImage(), target: nil, action: #selector(AppDelegate.toggleDisplay))

    private let keys = NSButton(image: NSImage(), target: nil, action: #selector(AppDelegate.toggleKeyShortcuts))

    private let audio = NSButton(image: NSImage(), target: nil, action: #selector(AppDelegate.toggleAudioCapture))

    func showAudioCapture(_ on: Bool) {
        let label = on ? "Leave the sound on the phone" : "Play the sound of the phone on this Mac"
        audio.image = NSImage(systemSymbolName: on ? "speaker.wave.2.fill" : "speaker.slash.fill", accessibilityDescription: label)
        audio.contentTintColor = on ? .labelColor : .secondaryLabelColor
        audio.toolTip = label
    }

    func showKeyShortcuts(_ on: Bool) {
        let label = on ? "Turn off the keyboard shortcuts (⌘K)" : "Turn on the keyboard shortcuts (⌘K)"
        keys.image = NSImage(systemSymbolName: on ? "keyboard.fill" : "keyboard", accessibilityDescription: label)
        keys.contentTintColor = on ? .labelColor : .secondaryLabelColor
        keys.toolTip = label
    }

    /// Whether the user turned off the screen of the phone from here; nil without any phone
    var displayOff: Bool? {
        didSet {
            let label = displayOff == true ? "Turn on the phone's screen" : "Turn off the phone's screen, and keep using it here"
            display.image = NSImage(systemSymbolName: displayOff == true ? "sun.max" : "moon", accessibilityDescription: label)
            display.toolTip = label
            display.isEnabled = displayOff != nil
        }
    }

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
        bar.layer?.cornerCurve = .continuous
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
        let settings = NSButton(
            image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")!,
            target: nil, action: #selector(AppDelegate.showSettings)) // found through the app delegate
        settings.toolTip = "Settings (⌘,)"
        let phones = NSButton(
            image: NSImage(systemSymbolName: "house", accessibilityDescription: "Your phones")!,
            target: nil, action: #selector(AppDelegate.showPhones))
        phones.toolTip = "Your phones (⌘0)"
        for button in [phones, keys, audio, display, settings] {
            button.isBordered = false
            button.symbolConfiguration = .init(pointSize: 13, weight: .regular)
            button.contentTintColor = .labelColor
            // The symbols have different widths: the same one for all, or they move when one changes
            button.widthAnchor.constraint(equalToConstant: 22).isActive = true
            button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        }
        showAudioCapture(AudioCapture.enabled)
        showKeyShortcuts(KeyShortcuts<NSEvent>.enabled)
        defer { displayOff = nil } // in a defer, to also set the icon
        for view in [close, minimize, phones, title, keys, audio, display, settings] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
            view.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        }
        // On a narrow phone, first leave the center, then cut the title: never widen the bar
        let centered = title.centerXAnchor.constraint(equalTo: bar.centerXAnchor)
        centered.priority = .init(200)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            minimize.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: 6),
            phones.leadingAnchor.constraint(equalTo: minimize.trailingAnchor, constant: 8),
            settings.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -8),
            display.trailingAnchor.constraint(equalTo: settings.leadingAnchor, constant: -4),
            audio.trailingAnchor.constraint(equalTo: display.leadingAnchor, constant: -4),
            keys.trailingAnchor.constraint(equalTo: audio.leadingAnchor, constant: -4),
            title.trailingAnchor.constraint(lessThanOrEqualTo: keys.leadingAnchor, constant: -8),
            centered,
            title.leadingAnchor.constraint(greaterThanOrEqualTo: phones.trailingAnchor, constant: 8),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(phoneResized), name: NSWindow.didResizeNotification, object: phoneWindow)
        phoneResized()
    }

    func show() {
        guard phoneWindow.isVisible, !phoneWindow.isMiniaturized, !phoneWindow.styleMask.contains(.fullScreen) else { return }
        place()
        if parent == nil { phoneWindow.addChildWindow(self, ordered: .above) } // moves with the phone
    }

    func hide() {
        phoneWindow.removeChildWindow(self)
        orderOut(nil)
    }

    /// For a change made without the pointer
    func showForAWhile() {
        show()
        hideSoon(after: 1.5)
    }

    private func hideSoon(after delay: Double = 0.6) {
        // Leave the time to go from the phone to the bar
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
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
