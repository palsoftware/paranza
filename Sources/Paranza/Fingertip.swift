// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// Lets the fingertip leave the phone, as a real finger would: a transparent window over the
/// whole screen, which clicks go through
final class FingertipWindow: NSWindow {
    private let fingertip = FingertipLayer()
    private var shown = false

    init() {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = .fullScreenAuxiliary // over the phone in full screen too
        hasShadow = false
        ignoresMouseEvents = true
        let view = NSView()
        view.layer = CALayer() // set before wantsLayer: the view hosts this layer
        view.wantsLayer = true
        view.layer?.addSublayer(fingertip)
        contentView = view
    }

    /// The position is on the screen; without one, it hides
    func show(at point: NSPoint?, over phone: NSWindow, touching: Bool, gliding: Bool) {
        shown = point != nil
        if shown, parent == nil, phone.isVisible, let screen = phone.screen {
            setFrame(screen.frame, display: false)
            phone.addChildWindow(self, ordered: .above)
        }
        let position = point.map { CGPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) }
        fingertip.show(at: position, touching: touching, gliding: gliding)
        guard !shown, parent != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in // after the fade
            guard !shown else { return }
            parent?.removeChildWindow(self)
            orderOut(nil)
        }
    }

    func flash(_ shortcut: Flick.Shortcut) { fingertip.flash(shortcut) }
}

/// For debugging: where Paranza really touches the phone, which can differ from the fingertip
final class TouchMarkerLayer: CALayer {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "debugPointer") as? Bool ?? true
    }

    override init() {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: 44, height: 44) // visible around the fingertip
        cornerRadius = 22
        borderColor = NSColor.systemOrange.cgColor
        borderWidth = 3
        isHidden = true
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Without a position, nothing touches the phone
    func show(at point: CGPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = point == nil || !Self.enabled
        if let point { position = point }
        CATransaction.commit()
    }
}

/// Replaces the cursor over the phone: it follows the fingers of the user, or the pointer
final class FingertipLayer: CALayer {
    private static let size = 32.0
    private let icon = CALayer()

    override init() {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        cornerRadius = Self.size / 2
        backgroundColor = CGColor(gray: 1, alpha: 0.45)
        borderColor = CGColor(gray: 0, alpha: 0.25) // visible on a white page too
        borderWidth = 1
        opacity = 0
        icon.frame = bounds.insetBy(dx: -Self.size, dy: -Self.size) // three times as large
        icon.cornerRadius = icon.bounds.width / 2
        icon.backgroundColor = .white
        icon.contentsGravity = .center
        icon.contentsScale = 2
        icon.opacity = 0
        addSublayer(icon)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Without a position, it hides. While it touches the screen it is smaller and brighter.
    func show(at point: CGPoint?, touching: Bool, gliding: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        opacity = point == nil ? 0 : 1
        backgroundColor = CGColor(gray: 1, alpha: touching ? 0.7 : 0.45)
        transform = touching ? CATransform3DMakeScale(0.8, 0.8, 1) : CATransform3DIdentity
        if let point {
            CATransaction.setDisableActions(!gliding) // follow the finger without any lag
            position = point
        }
        CATransaction.commit()
    }

    /// Show for a moment which gesture was recognized
    func flash(_ shortcut: Flick.Shortcut) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        icon.contents = Self.image(shortcut)?.layerContents(forContentsScale: icon.contentsScale)
        CATransaction.commit()
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.7, 1]
        fade.duration = 0.8
        icon.add(fade, forKey: "flash")
        let noBorder = CABasicAnimation(keyPath: "borderWidth") // it is drawn over the icon
        (noBorder.fromValue, noBorder.toValue, noBorder.duration) = (0, 0, fade.duration)
        add(noBorder, forKey: "flash")
    }

    static func image(_ shortcut: Flick.Shortcut, color: String = "black") -> NSImage? {
        let path = switch shortcut {
        case .back: "M20 11H7.83l5.59-5.59L12 4l-8 8 8 8 1.41-1.41L7.83 13H20v-2z"
        case .home: "M10 20v-6h4v6h5v-8h3L12 3 2 12h3v8z"
        case .notifications: "M12 22c1.1 0 2-.9 2-2h-4c0 1.1.89 2 2 2zm6-6v-5c0-3.07-1.64-5.64-4.5-6.32V4c0-.83-.67-1.5-1.5-1.5s-1.5.67-1.5 1.5v.68C7.63 5.36 6 7.92 6 11v5l-2 2v1h16v-1l-2-2z"
        case .recents: "M7 19h10V4H7v15zm-5-2h4V6H2v11zM18 6v11h4V6h-4z"
        }
        return materialIcon(path, size: 56, color: color)
    }

    /// The system can only hide the cursor everywhere, so this one has nothing to see
    static let noCursor = NSCursor(image: NSImage(size: NSSize(width: 16, height: 16)), hotSpot: .zero)
}

/// Material Icons, by Google
func materialIcon(_ path: String, size: Int, color: String = "black") -> NSImage? {
    NSImage(data: Data("<svg xmlns='http://www.w3.org/2000/svg' width='\(size)' height='\(size)' viewBox='0 0 24 24'><path fill='\(color)' d='\(path)'/></svg>".utf8))
}
