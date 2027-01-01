// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AVFoundation
import AppKit
import SwiftUI

/// Shows the phone screen and turns mouse, trackpad and keyboard events into messages
final class PhoneView: NSView, NSTextInputClient {
    let videoLayer = AVSampleBufferDisplayLayer()
    var videoSize: VideoSize? {
        didSet {
            window?.invalidateCursorRects(for: self)
            if videoSize != oldValue { cancelSwipe() } // it started on a screen of another shape
            moveFingertip()
            if landscape != (oldValue.map { $0.width > $0.height } ?? false) { showFullScreenButton() }
        }
    }
    var landscape: Bool { videoSize.map { $0.width > $0.height } ?? false }
    var toggleFullScreen: () -> Void = {}
    let fullScreenButton = FullScreenButton()
    var send: (ControlMessage) -> Void = { _ in }
    var touched: (_ time: TimeInterval) -> Void = { _ in }
    var swipeEnded: (_ speed: Double, _ length: Double, _ shortcut: Flick.Shortcut?) -> Void = { _, _, _ in }

    /// The screen of the phone is off: the mascot invites to click, and a click wakes it up
    var asleep = false {
        didSet {
            guard asleep != oldValue else { return }
            mascot.isHidden = !asleep
            if asleep { mascot.start() } else { mascot.stop() }
            window?.invalidateCursorRects(for: self)
            moveFingertip()
            updateInUse()
            showFullScreenButton()
            setAccessibilityElement(asleep)
            setAccessibilityRole(asleep ? .button : nil)
            setAccessibilityLabel(asleep ? "Wake the phone" : nil)
        }
    }
    /// The connection dropped: the mascot looks for the phone instead of sleeping
    var searching = false { didSet { mascot.pose = searching ? .searching : nil } }
    /// What is missing to see the phone, over the mascot
    func show(_ state: PhoneState?, of phoneID: String) {
        let state = state.flatMap { PhoneStateView.explains($0) ? $0 : nil }
        guard state != shown else { return }
        shown = state
        if let explanation {
            explanation.removeFromSuperview()
            self.explanation = nil
            window?.makeFirstResponder(self) // the keys go to the phone again
        }
        guard let state else { return }
        let content = PhoneStateView(phoneID: phoneID, state: state).environment(\.colorScheme, .dark)
        let view = NSHostingView(rootView: content.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black))
        view.sizingOptions = [] // the window keeps its size
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        explanation = view
    }
    private var shown: PhoneState?
    private var explanation: NSView?
    private let mascot = MascotLayer()
    private let fingertip = FingertipWindow()
    private let marker = TouchMarkerLayer()
    private var hovering = false { didSet { updateInUse() } }

    /// The user is about to touch the phone: the pointer is over it, or the keyboard types on it
    private(set) var inUse = false { didSet { if inUse != oldValue { inUseChanged(inUse) } } }
    var inUseChanged: (Bool) -> Void = { _ in }
    private func updateInUse() { inUse = !asleep && (hovering || window?.isKeyWindow == true) }

    private var touching = false
    private var mouseStart = VideoPoint(x: 0, y: 0)
    private enum ThreeFingers { case none, started(NSPoint), decided }
    private var threeFingers = ThreeFingers.none
    private var swipedUp = false
    private var pointerStart: CGPoint? // on the screen, when three fingers landed
    private var pointerHeld = false
    private var mostFingers = 0 // since the trackpad was free
    private var ignoreUntil: TimeInterval = 0 // what remains of a gesture already recognized
    private var swipe: Swipe?
    private var flick = Flick(start: 0)
    let keys = KeyShortcuts<NSEvent>()
    private var markedText = "" // dead key or input method in progress

    override init(frame: NSRect) {
        super.init(frame: frame)
        keys.type = { [unowned self] in type($0) }
        keys.trigger = { [unowned self] in trigger($0) }
        layer = videoLayer // set before wantsLayer: the view hosts this layer
        wantsLayer = true
        videoLayer.backgroundColor = .black
        videoLayer.videoGravity = .resizeAspect
        // The times of the frames are on the clock of the Mac
        var timebase: CMTimebase?
        let clock = CMClockGetHostTimeClock()
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: clock, timebaseOut: &timebase)
        if let timebase {
            CMTimebaseSetTime(timebase, time: CMClockGetTime(clock))
            CMTimebaseSetRate(timebase, rate: 1)
            videoLayer.controlTimebase = timebase
        }
        allowedTouchTypes = [.indirect] // the fingers on the trackpad, for the gestures with three
        mascot.isHidden = true
        videoLayer.addSublayer(mascot)
        videoLayer.addSublayer(fullScreenButton)
        videoLayer.addSublayer(marker)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true) // follow the window without any lag
        mascot.frame = bounds
        fullScreenButton.position = CGPoint(x: bounds.minX + 22, y: bounds.maxY - 22)
        CATransaction.commit()
        moveFingertip()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    private func wakeUp() { ControlMessage.wakeUp.forEach(send) }

    override func accessibilityPerformPress() -> Bool {
        guard asleep else { return false }
        wakeUp()
        return true
    }

    // MARK: Fingertip

    /// Where the video is in this view
    private var videoRect: NSRect? {
        guard let size = videoSize else { return nil }
        let rect = AVMakeRect(aspectRatio: NSSize(width: size.width, height: size.height), insideRect: bounds)
        return rect.width > 0 && rect.height > 0 ? rect : nil
    }

    override func resetCursorRects() {
        if let videoRect, !asleep { addCursorRect(videoRect, cursor: FingertipLayer.noCursor) }
    }

    override func viewDidMoveToWindow() {
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyWindowChanged), name: name, object: window)
        }
    }

    @objc private func keyWindowChanged() {
        moveFingertip()
        updateInUse()
    }

    private func viewPoint(_ point: VideoPoint, in rect: NSRect, of size: VideoSize) -> NSPoint {
        NSPoint(
            x: rect.minX + Double(point.x) / Double(size.width) * rect.width,
            y: rect.maxY - Double(point.y) / Double(size.height) * rect.height)
    }

    /// The fingertip follows the fingers of the user, even out of the phone, or the pointer when
    /// nothing touches the screen. The marker shows what the phone receives instead.
    private func moveFingertip(gliding: Bool = false) {
        guard let window else { return }
        var (natural, real): (NSPoint?, NSPoint?)
        if let videoRect, let videoSize, !asleep {
            let pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if let swipe {
                let start = viewPoint(swipe.start, in: videoRect, of: videoSize)
                natural = NSPoint(x: start.x + swipe.travelled.dx, y: start.y - swipe.travelled.dy)
                real = !swipe.touches ? nil : viewPoint(swipe.point, in: videoRect, of: videoSize)
            } else if touching {
                natural = pointer
                real = NSPoint(
                    x: min(max(pointer.x, videoRect.minX), videoRect.maxX),
                    y: min(max(pointer.y, videoRect.minY), videoRect.maxY))
            } else if hovering, window.isKeyWindow, videoRect.contains(pointer) {
                natural = pointer // in the other cases macOS shows its own cursor
            }
        }
        marker.show(at: real)
        fingertip.show(
            at: natural.map { window.convertPoint(toScreen: convert($0, to: nil)) }, over: window,
            touching: touching || swipe != nil, gliding: gliding)
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        moveFingertip()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        moveFingertip()
    }

    override func mouseMoved(with event: NSEvent) {
        moveFingertip()
        showFullScreenButton()
    }

    private func showFullScreenButton() {
        if landscape, !asleep { fullScreenButton.showForAWhile() } else { fullScreenButton.hide() }
    }

    // MARK: Mouse and trackpad

    // One click is enough to wake the phone, even from another app
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { asleep }

    /// Position in the video, clamped to its edges, and whether the event was inside
    private func locate(_ event: NSEvent) -> (point: VideoPoint, size: VideoSize, inside: Bool)? {
        guard let size = videoSize, let rect = videoRect else { return nil }
        let ratio = NSSize(width: size.width, height: size.height)
        let location = convert(event.locationInWindow, from: nil)
        let x = Int((location.x - rect.minX) / rect.width * ratio.width)
        let y = Int((rect.maxY - location.y) / rect.height * ratio.height)
        let point = VideoPoint(x: min(max(x, 0), size.width - 1), y: min(max(y, 0), size.height - 1))
        return (point, size, rect.contains(location))
    }

    override func mouseDown(with event: NSEvent) {
        if asleep { return wakeUp() }
        if fullScreenButton.shown, fullScreenButton.frame.contains(convert(event.locationInWindow, from: nil)) {
            return toggleFullScreen()
        }
        guard event.timestamp >= ignoreUntil, let (point, size, inside) = locate(event), inside else { return }
        cancelSwipe() // fingers may rest on the trackpad while another one clicks
        touching = true
        mouseStart = point
        moveFingertip()
        keys.touched()
        send(.touch(.down, point, size))
        touched(event.timestamp)
    }

    override func mouseDragged(with event: NSEvent) {
        moveFingertip()
        guard touching, let (point, size, _) = locate(event) else { return }
        send(.touch(.move, point, size))
    }

    override func mouseUp(with event: NSEvent) {
        releasePointer()
        guard touching, let (point, size, _) = locate(event) else { return }
        touching = false
        moveFingertip()
        send(.touch(.up, point, size))
    }

    override func rightMouseDown(with event: NSEvent) {
        cancelSwipe() // this click is made with two fingers
        keys.touched()
        send(.backOrScreenOn(.down))
    }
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

    /// Two fingers on the trackpad are one finger on the phone, under the cursor. It touches the
    /// screen as soon as they rest, before any movement: it can stop a list or hold an icon.
    private func trackpadScroll(with event: NSEvent) {
        if event.phase.contains(.mayBegin) {
            cancelSwipe()
            startSwipe(event)
        } else if event.phase.contains(.began), swipe == nil {
            startSwipe(event) // the fingers were already moving when they landed
        }
        let delta = CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        flick.add(delta, at: event.timestamp)
        // The shortcuts measure the real gesture instead, and what is carried must stay under the finger
        moveSwipe(by: swipe?.held == true ? delta : flick.stretched(delta), at: event.timestamp)
        if event.phase.contains(.ended), swipe != nil {
            let shortcut = flick.shortcut(at: event.timestamp)
            let velocity = flick.velocity(at: event.timestamp)
            swipeEnded(hypot(velocity.dx, velocity.dy), flick.length, shortcut)
            if let shortcut { trigger(shortcut) }
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            if flick.onlyRested(until: event.timestamp) { cancelSwipe() } else { liftSwipe() }
        }
    }

    private func startSwipe(_ event: NSEvent) {
        flick = Flick(start: event.timestamp)
        guard !touching, !asleep, event.timestamp >= ignoreUntil, let (start, size, inside) = locate(event), inside else { return }
        swipe = Swipe(start: start, size: size, at: event.timestamp)
        moveFingertip()
        keys.touched()
        send(.touch(.down, start, size, finger: .trackpadA))
        touched(event.timestamp)
    }

    private func moveSwipe(by delta: CGVector, at time: TimeInterval) {
        guard swipe != nil, let videoSize, let videoRect else { return }
        let messages = swipe!.move(by: delta, at: time, scale: Double(videoSize.width) / videoRect.width)
        moveFingertip()
        messages.forEach(send)
    }

    override func touchesBegan(with event: NSEvent) { trackFingers(event) }
    override func touchesMoved(with event: NSEvent) { trackFingers(event) }
    override func touchesEnded(with event: NSEvent) { trackFingers(event) }
    override func touchesCancelled(with event: NSEvent) {
        (threeFingers, mostFingers, swipedUp) = (.none, 0, false)
    }

    private func trackFingers(_ event: NSEvent) {
        let touches = event.touches(matching: .touching, in: self)
        var center = NSPoint.zero // in points, 72 per inch of trackpad
        for touch in touches {
            center.x += touch.normalizedPosition.x * touch.deviceSize.width / Double(touches.count)
            center.y += touch.normalizedPosition.y * touch.deviceSize.height / Double(touches.count)
        }
        fingersMoved(touches.count, center: center, at: event.timestamp)
    }

    /// macOS does not report a swipe with three fingers which it may use to drag. A drag which goes
    /// up has already touched the phone: replace that touch.
    func fingersMoved(_ count: Int, center: NSPoint, at time: TimeInterval) {
        if mostFingers == 0, count > 0 { releasePointer() } // a new gesture
        mostFingers = max(mostFingers, count)
        if count != 3 || mostFingers > 3 {
            threeFingers = .none
        } else if case .none = threeFingers {
            threeFingers = .started(center)
            pointerStart = CGEvent(source: nil)?.location
        } else if case let .started(start) = threeFingers,
            let up = Flick.isThreeFingerSwipeUp(CGVector(dx: center.x - start.x, dy: start.y - center.y)) {
            threeFingers = .decided
            if up, !asleep {
                swipedUp = true
                holdPointer()
                trigger(.recents)
            }
        }
        if swipedUp { ignoreUntil = time + 0.4 } // the same fingers must not touch the phone again
        if count == 0 { (mostFingers, swipedUp) = (0, false) }
    }

    /// The drag of macOS has also moved the pointer: put it back, and keep it there while the
    /// drag ends, or it would jump at the next movement
    private func holdPointer() {
        guard let pointerStart else { return }
        pointerHeld = true
        CGAssociateMouseAndMouseCursorPosition(0)
        CGWarpMouseCursorPosition(pointerStart)
        // Whatever happens, never leave the user without a pointer
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.releasePointer() }
    }

    private func releasePointer() {
        guard pointerHeld else { return }
        pointerHeld = false
        CGAssociateMouseAndMouseCursorPosition(1)
        moveFingertip()
    }

    func trigger(_ shortcut: Flick.Shortcut) {
        keys.touched()
        fingertip.flash(shortcut)
        switch shortcut {
        case .back: replaceTouch(with: [.backOrScreenOn(.down), .backOrScreenOn(.up)])
        case .home: replaceTouch(with: ControlMessage.home)
        case .notifications: replaceTouch(with: [.expandNotifications])
        case .recents: replaceTouch(with: ControlMessage.recents)
        }
    }

    /// The finger may have moved the page: put it back and cancel the touch, then send the shortcut
    private func replaceTouch(with shortcut: [ControlMessage]) {
        if touching, let videoSize {
            touching = false
            swipe = Swipe(start: mouseStart, size: videoSize, at: 0, finger: .mouse)
        }
        guard var current = swipe else { return shortcut.forEach(send) }
        swipe = nil
        moveFingertip(gliding: true)
        current.putBack().forEach(send)
        // Android drops a movement which is cancelled within the same frame
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [self] in
            current.cancel(in: videoSize).forEach(send)
            shortcut.forEach(send)
        }
    }

    /// Lift the finger without any tap or inertia
    private func cancelSwipe() {
        guard let current = swipe else { return }
        swipe = nil
        moveFingertip(gliding: true)
        current.cancel(in: videoSize).forEach(send)
    }

    private func liftSwipe() {
        guard let current = swipe else { return }
        swipe = nil
        moveFingertip(gliding: true) // back to the pointer, where the next gesture starts
        current.lift(in: videoSize).forEach(send)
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
        let plain = event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
        if event.keyCode == 53, plain, markedText.isEmpty, window?.styleMask.contains(.fullScreen) == true { // Escape
            if !event.isARepeat { toggleFullScreen() }
            return
        }
        if asleep { return wakeUp() } // never type on a screen that nobody sees
        keys.press(.init(
            event: event,
            shortcut: KeyShortcuts<NSEvent>.enabled && plain && markedText.isEmpty
                ? KeyShortcuts<NSEvent>.shortcut(for: event.charactersIgnoringModifiers) : nil,
            writes: androidKey(for: event) == nil || event.keyCode == 51, // Backspace
            repeated: event.isARepeat, time: ProcessInfo.processInfo.systemUptime))
    }

    private func type(_ event: NSEvent) {
        if markedText.isEmpty, let code = androidKey(for: event) {
            let meta = Self.meta(event)
            send(.key(.down, code: code, meta: meta))
            send(.key(.up, code: code, meta: meta))
        } else {
            // Handles the keyboard layout and the dead keys, then calls insertText()
            interpretKeyEvents([event])
        }
    }

    private func androidKey(for event: NSEvent) -> UInt32? {
        if let code = Self.keys[event.keyCode] { return code }
        // Cmd+letter on the Mac is Ctrl+letter on the phone (select all, undo...)
        guard !event.modifierFlags.isDisjoint(with: [.command, .control]),
              let letter = event.charactersIgnoringModifiers?.lowercased().utf8.first,
              UInt8(ascii: "a")...UInt8(ascii: "z") ~= letter
        else { return nil }
        return 29 + UInt32(letter - UInt8(ascii: "a"))
    }

    /// Cmd is the Ctrl of Android. But to move and delete in a text, the Mac uses Option for a word
    /// and Cmd for a line, and Android uses Ctrl for a word and Alt for a line.
    private static func meta(_ event: NSEvent) -> UInt32 {
        let flags = event.modifierFlags
        let edits = [51, 117, 123, 124, 125, 126].contains(event.keyCode) // Backspace, Delete, arrows
        let ctrl = flags.contains(.control) || flags.contains(edits ? .option : .command)
        let alt = flags.contains(edits ? .command : .option)
        return (flags.contains(.shift) ? 0x41 : 0) | (alt ? 0x12 : 0) | (ctrl ? 0x3000 : 0)
    }

    private func type(_ text: String) {
        ControlMessage.typing(text).forEach(send)
    }

    @objc func copy(_ sender: Any?) { asleep ? wakeUp() : send(.copy(cut: false)) }
    @objc func cut(_ sender: Any?) { asleep ? wakeUp() : send(.copy(cut: true)) }

    // Cmd+Z, Cmd+Shift+Z and Cmd+A are in the menu for the text fields of the Mac: here they are still those of the phone
    @objc func undo(_ sender: Any?) { type(ctrl: "z") }
    @objc func redo(_ sender: Any?) { type(ctrl: "z", shift: true) }
    override func selectAll(_ sender: Any?) { type(ctrl: "a") }

    private func type(ctrl letter: Character, shift: Bool = false) {
        if asleep { return wakeUp() }
        keys.touched() // as after any key which does not write
        let (code, meta): (UInt32, UInt32) = (29 + UInt32(letter.asciiValue! - UInt8(ascii: "a")), 0x3000 | (shift ? 0x41 : 0))
        send(.key(.down, code: code, meta: meta))
        send(.key(.up, code: code, meta: meta))
    }

    @objc func paste(_ sender: Any?) {
        if asleep { return wakeUp() }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        guard text.utf8.count <= ControlMessage.maxPasteLength else { return NSSound.beep() }
        send(.clipboard(text, .pasted))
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
