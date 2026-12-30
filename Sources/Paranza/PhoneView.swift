import AVFoundation
import AppKit

/// Shows the phone screen and turns mouse, trackpad and keyboard events into messages
final class PhoneView: NSView, NSTextInputClient {
    let videoLayer = AVSampleBufferDisplayLayer()
    var videoSize: VideoSize?
    var send: (ControlMessage) -> Void = { _ in }

    /// The finger driven by the trackpad, in video coordinates
    private struct Swipe {
        let start: VideoPoint
        var x: Double
        var y: Double
        let size: VideoSize
        var finger: ControlMessage.Finger
        var point: VideoPoint { VideoPoint(x: Int(x), y: Int(y)) }
    }

    /// The screen of the phone is off: the mascot invites to click, and a click wakes it up
    var asleep = false {
        didSet {
            guard asleep != oldValue else { return }
            mascot.isHidden = !asleep
            if asleep { mascot.start() } else { mascot.stop() }
            setAccessibilityElement(asleep)
            setAccessibilityRole(asleep ? .button : nil)
            setAccessibilityLabel(asleep ? "Wake the phone" : nil)
        }
    }
    private let mascot = MascotLayer()

    private var touching = false
    private var swipe: Swipe?
    private var pendingSwipe: CGVector? // movement before the finger touches the screen
    private var markedText = "" // dead key or input method in progress

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = videoLayer // set before wantsLayer: the view hosts this layer
        wantsLayer = true
        videoLayer.backgroundColor = .black
        videoLayer.videoGravity = .resizeAspect
        mascot.isHidden = true
        videoLayer.addSublayer(mascot)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true) // follow the window without any lag
        mascot.frame = bounds
        CATransaction.commit()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    private func wakeUp() { ControlMessage.wakeUp.forEach(send) }

    override func accessibilityPerformPress() -> Bool {
        guard asleep else { return false }
        wakeUp()
        return true
    }

    // MARK: Mouse and trackpad

    // One click is enough to wake the phone, even from another app
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { asleep }

    /// Position in the video, clamped to its edges, and whether the event was inside
    private func locate(_ event: NSEvent) -> (point: VideoPoint, size: VideoSize, inside: Bool)? {
        guard let size = videoSize else { return nil }
        let ratio = NSSize(width: size.width, height: size.height)
        let rect = AVMakeRect(aspectRatio: ratio, insideRect: bounds)
        guard rect.width > 0, rect.height > 0 else { return nil }
        let location = convert(event.locationInWindow, from: nil)
        let x = Int((location.x - rect.minX) / rect.width * ratio.width)
        let y = Int((rect.maxY - location.y) / rect.height * ratio.height)
        let point = VideoPoint(x: min(max(x, 0), size.width - 1), y: min(max(y, 0), size.height - 1))
        return (point, size, rect.contains(location))
    }

    override func mouseDown(with event: NSEvent) {
        if asleep { return wakeUp() }
        guard let (point, size, inside) = locate(event), inside else { return }
        touching = true
        send(.touch(.down, point, size))
    }

    override func mouseDragged(with event: NSEvent) {
        guard touching, let (point, size, _) = locate(event) else { return }
        send(.touch(.move, point, size))
    }

    override func mouseUp(with event: NSEvent) {
        guard touching, let (point, size, _) = locate(event) else { return }
        touching = false
        send(.touch(.up, point, size))
    }

    override func rightMouseDown(with event: NSEvent) { send(.backOrScreenOn(.down)) }
    override func rightMouseUp(with event: NSEvent) { send(.backOrScreenOn(.up)) }

    override func scrollWheel(with event: NSEvent) {
        // Only a trackpad has phases, and its gestures must feel like a real finger
        if !event.phase.isEmpty {
            trackpadScroll(with: event)
        } else if event.momentumPhase.isEmpty { // Android adds its own inertia
            guard let (point, size, inside) = locate(event), inside else { return }
            // Without phases, a precise device still reports points instead of notches
            let scale = event.hasPreciseScrollingDeltas ? 0.1 : 1
            let (x, y) = (-event.scrollingDeltaX * scale, event.scrollingDeltaY * scale)
            guard x != 0 || y != 0 else { return }
            send(.scroll(point, size, horizontal: x, vertical: y))
        }
    }

    /// Two fingers on the trackpad are one finger on the phone, starting under the cursor
    private func trackpadScroll(with event: NSEvent) {
        if event.phase.contains(.began) {
            liftSwipe()
            pendingSwipe = .zero
        }
        let delta = CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        if swipe != nil {
            moveSwipe(by: delta)
        } else if var pending = pendingSwipe {
            pending.dx += delta.dx
            pending.dy += delta.dy
            pendingSwipe = pending
            // Wait for a real movement, otherwise Android would see a tap
            if hypot(pending.dx, pending.dy) >= 10 {
                pendingSwipe = nil
                startSwipe(event)
                moveSwipe(by: pending)
            }
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            liftSwipe()
            pendingSwipe = nil
        }
    }

    private func startSwipe(_ event: NSEvent) {
        guard !touching, let (start, size, inside) = locate(event), inside else { return }
        swipe = Swipe(start: start, x: Double(start.x), y: Double(start.y), size: size, finger: .trackpadA)
        send(.touch(.down, start, size, finger: .trackpadA))
    }

    private func moveSwipe(by delta: CGVector) {
        guard var current = swipe, delta != .zero else { return }
        let size = current.size
        let ratio = NSSize(width: size.width, height: size.height)
        let scale = ratio.width / AVMakeRect(aspectRatio: ratio, insideRect: bounds).width
        // Distance to the edge the finger is moving to: now, and from where the gesture started
        let up = delta.dy < 0
        let left = up ? current.y : ratio.height - current.y
        let room = up ? Double(current.start.y) : ratio.height - Double(current.start.y)
        if left - abs(delta.dy) * scale < ratio.height / 50, room > ratio.height / 16, delta.dy != 0 {
            // No more room: put another finger where the gesture started, then lift this one.
            // The view keeps scrolling with the new finger, without any jump or inertia.
            let old = current
            current.finger = old.finger == .trackpadA ? .trackpadB : .trackpadA
            current.y = Double(old.start.y)
            send(.touch(.down, current.point, size, finger: current.finger))
            send(.touch(.up, old.point, size, finger: old.finger))
        }
        // Horizontally, stop at the edge: a swipe must not turn several pages
        current.x = min(max(current.x + delta.dx * scale, 0), ratio.width - 1)
        current.y = min(max(current.y + delta.dy * scale, 0), ratio.height - 1)
        swipe = current
        send(.touch(.move, current.point, size, finger: current.finger))
    }

    private func liftSwipe() {
        guard let current = swipe else { return }
        swipe = nil
        send(.touch(.up, current.point, current.size, finger: current.finger))
    }

    // MARK: Keyboard

    /// macOS virtual key code to Android key code, for keys which do not produce text
    private static let keys: [UInt16: UInt32] = [
        36: 66, 76: 66, // Return, Enter
        48: 61, 51: 67, 117: 112, 53: 111, // Tab, Backspace, Delete, Escape
        123: 21, 124: 22, 125: 20, 126: 19, // Left, Right, Down, Up
        115: 122, 119: 123, 116: 92, 121: 93, // Home, End, Page up, Page down
    ]

    override func keyDown(with event: NSEvent) {
        if asleep { return wakeUp() } // never type on a screen that nobody sees
        if markedText.isEmpty, let code = androidKey(for: event) {
            let meta = Self.meta(event.modifierFlags)
            send(.key(.down, code: code, meta: meta))
            send(.key(.up, code: code, meta: meta))
        } else {
            // Handles the keyboard layout and the dead keys, then calls insertText()
            interpretKeyEvents([event])
        }
    }

    private func androidKey(for event: NSEvent) -> UInt32? {
        if let code = Self.keys[event.keyCode] { return code }
        // Ctrl+letter is a shortcut on the phone (Ctrl+a, Ctrl+c...)
        guard event.modifierFlags.contains(.control),
              let letter = event.charactersIgnoringModifiers?.lowercased().utf8.first,
              UInt8(ascii: "a")...UInt8(ascii: "z") ~= letter
        else { return nil }
        return 29 + UInt32(letter - UInt8(ascii: "a"))
    }

    private static func meta(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        (flags.contains(.shift) ? 0x41 : 0) | (flags.contains(.option) ? 0x12 : 0)
            | (flags.contains(.control) ? 0x3000 : 0)
    }

    private func type(_ text: String) {
        ControlMessage.typing(text).forEach(send)
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        guard text.utf8.count <= ControlMessage.maxPasteLength else { return NSSound.beep() }
        send(.paste(text))
    }

    // MARK: NSTextInputClient

    func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        if !text.isEmpty { type(text) }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = (string as? NSAttributedString)?.string ?? string as? String ?? ""
    }

    func unmarkText() { markedText = "" }
    func hasMarkedText() -> Bool { !markedText.isEmpty }
    func markedRange() -> NSRange {
        markedText.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: markedText.utf16.count)
    }
    func selectedRange() -> NSRange { NSRange(location: markedText.utf16.count, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect { window?.frame ?? .zero }
    override func doCommand(by selector: Selector) {} // no beep for unsupported keys
}
