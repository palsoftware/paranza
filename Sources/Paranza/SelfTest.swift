import Foundation

func selfTest() {
    precondition(PacketHeader([0x80, 0, 0, 0, 0, 0, 4, 0xc4, 0, 0, 0xa, 0x98]) == .session(width: 1220, height: 2712))
    precondition(PacketHeader([0x20, 0, 0, 0, 0, 0, 0, 9, 0, 0, 1, 2]) == .media(size: 258, captured: 0.000_009))
    precondition(PacketHeader([0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0]) == nil)
    precondition(PacketHeader([0, 0, 0, 0, 0, 0, 0, 9, 0xff, 0, 0, 0]) == nil)
    precondition(PacketHeader([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9]) == nil)

    let units = H264Converter.nalUnits([0, 0, 0, 1, 0x67, 1, 0, 0, 0, 1, 0x68, 2, 0, 0, 1, 0x65, 0, 0, 3, 1])
    precondition(units.map(Array.init) == [[0x67, 1], [0x68, 2], [0x65, 0, 0, 3, 1]])
    precondition(H264Converter.nalUnits([]).isEmpty)
    precondition(H264Converter.nalUnits([0, 0, 1]).isEmpty)
    var converter = H264Converter()
    precondition(converter.sampleBuffer(from: [0, 0, 1, 0x65, 1], showAt: { .zero }) == nil, "no picture before the configuration")

    // Frames captured every 16 ms and delivered in a group are shown every 16 ms
    var pacer = Pacer()
    func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
    func shown(_ captured: Double, _ arrived: Double) -> Double {
        pacer.showTime(captured: captured, arrived: arrived, buffer: 0.1)
    }
    precondition(close(shown(5, 100), 100.1))
    precondition(close(shown(5.016, 100.05), 100.116))
    precondition(close(shown(5.032, 100.05), 100.132))
    precondition(close(shown(5.048, 100.040), 100.140), "a faster frame")
    precondition(shown(5.049, 100.041) > 100.140, "in order")
    precondition(close(shown(5.2, 100.5), 100.5), "too late: now")
    precondition(close(shown(6, 900), 900.1), "the phone slept")

    precondition(Flick.Shortcut.allCases.allSatisfy { FingertipLayer.image($0)?.size.width == 56 }, "icons")
    precondition(FullScreenButton.image(exit: true) != nil && FullScreenButton.image(exit: false) != nil, "full screen icons")

    var clocks = ClockSync()
    precondition(clocks.offset == nil)
    clocks.add(sent: 10, received: 10.1, remote: 500)
    clocks.add(sent: 11, received: 11.01, remote: 501.005) // the fastest one is the most exact
    clocks.add(sent: 12, received: 12.2, remote: 502.15)
    precondition(close(clocks.offset!, 490) && close(clocks.error!, 0.005))

    // Expected bytes from app/tests/test_control_msg_serialize.c in scrcpy
    func check(_ message: ControlMessage, _ expected: [UInt8]) {
        precondition(message.bytes == expected, "\(message)")
    }
    let size = VideoSize(width: 1080, height: 1920)
    check(.key(.up, code: 66, meta: 0x41), [0, 1, 0, 0, 0, 0x42, 0, 0, 0, 0, 0, 0, 0, 0x41])
    check(.expandNotifications, [5])
    check(.displayPower(on: true), [10, 1])
    check(.displayPower(on: false), [10, 0])
    check(.text("hi"), [1, 0, 0, 0, 2, 0x68, 0x69])
    check(.touch(.down, VideoPoint(x: 100, y: 200), size), [
        2, 0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe, 0, 0, 0, 0x64, 0, 0, 0, 0xc8,
        4, 0x38, 7, 0x80, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0,
    ])
    check(.scroll(VideoPoint(x: 260, y: 1026), size, horizontal: 16, vertical: -99), [
        3, 0, 0, 1, 4, 0, 0, 4, 2, 4, 0x38, 7, 0x80, 0x7f, 0xff, 0x80, 0, 0, 0, 0, 0,
    ])
    check(.backOrScreenOn(.up), [4, 1])

    precondition(Phone.isAwake(log: "0\n1\n0\n") == false && Phone.isAwake(log: "0\n1\n") == true)
    precondition(Phone.isAwake(log: "--------- beginning of events\n") == nil)
    precondition(Phone.isAwake(log: "false\n") == false && Phone.isAwake(log: "false\n0\n1\n") == true)
    precondition(MascotLayer.frames.count == 20)
    check(.paste("ab"), [9, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0x61, 0x62])

    func isPasted(_ text: String) -> Bool {
        if case .paste = ControlMessage.typing(text).first { return true }
        return false
    }
    precondition(!isPasted("Café, naïve, señor!") && !isPasted("e\u{300}"))
    precondition(isPasted("€") && isPasted("👍") && isPasted("ç") && isPasted(String(repeating: "a", count: 301)))

    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1079)
    let (portrait, landscape) = (NSSize(width: 1220, height: 2712), NSSize(width: 2712, height: 1220))
    let first = windowFrame(for: portrait, current: nil, in: screen)
    precondition(first.height == 971 && abs(first.midX - screen.midX) <= 1, "first time: large and centered")
    let moved = NSRect(x: -50, y: 20, width: 360, height: 800)
    precondition(windowFrame(for: portrait, current: moved, in: screen) == moved, "stays where it was left")
    let turned = windowFrame(for: landscape, current: first, in: screen)
    precondition(turned.width == 971 && turned.height == 437 && abs(turned.midY - first.midY) <= 1, "rotation")
    precondition(windowFrame(for: portrait, current: turned, in: screen).size == first.size, "and back")
    precondition(screen.contains(windowFrame(for: landscape, current: moved, in: screen)), "never turned out of the screen")

    func shortcut(_ dx: Double, _ dy: Double, events: Int, pause: Double = 0.008) -> Flick.Shortcut? {
        var flick = Flick(start: 0)
        for i in 0..<events { flick.add(CGVector(dx: dx, dy: dy), at: Double(i) * 0.008) }
        return flick.shortcut(at: Double(events - 1) * 0.008 + pause, speed: 3000, length: 150)
    }
    precondition(shortcut(-40, 0, events: 12) == .back && shortcut(40, 0, events: 12) == .back, "fast to a side")
    precondition(shortcut(0, -40, events: 12) == .home && shortcut(0, 40, events: 12) == .notifications, "fast up, down")
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 2, dy: -20), length: 100) == nil, "too early")
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 5, dy: -30), length: 100) == true)
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 5, dy: 30), length: 100) == false, "a drag down")
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 25, dy: -20), length: 100) == false, "a diagonal drag")
    precondition(shortcut(-12, 0, events: 30) == nil && shortcut(12, 0, events: 30) == nil, "a normal swipe turns the page")
    precondition(shortcut(0, -12, events: 30) == nil && shortcut(0, 12, events: 30) == nil, "a normal swipe scrolls the list")
    precondition(shortcut(-40, 30, events: 12) == .back && shortcut(30, -40, events: 12) == .home, "the main direction")
    precondition(shortcut(-40, 0, events: 12, pause: 0.2) == nil, "stopped before lifting")
    precondition(shortcut(-60, 0, events: 1) == nil, "a single event")
    precondition(shortcut(-48, 0, events: 3) == nil && shortcut(-60, 0, events: 3) == .back, "fast but short")

    var rest = Flick(start: 0)
    precondition(rest.onlyRested(until: 0.2) && !rest.onlyRested(until: 0.8), "a rest is no tap, a hold is a long press")
    rest.add(CGVector(dx: 0, dy: 12), at: 0.1)
    precondition(!rest.onlyRested(until: 0.2), "a short movement counts")

    var turning = NSRect(x: 648, y: 58, width: 436, height: 969)
    for _ in 0..<10 {
        for video in [NSSize(width: 1920, height: 864), NSSize(width: 864, height: 1920)] {
            turning = windowFrame(for: video, current: turning, in: screen)
            turning.size = video.width > video.height ? NSSize(width: 969, height: 436) : NSSize(width: 436, height: 969) // as macOS does
        }
    }
    precondition(turning.origin == NSPoint(x: 648, y: 58), "turning many times does not move the window")

    testSwipe()

    let panel = NSSize(width: 340, height: 160)
    precondition(panelOrigin(for: panel, beside: moved, in: screen) == NSPoint(x: 322, y: 660), "right")
    precondition(panelOrigin(for: panel, beside: moved.offsetBy(dx: 1200, dy: 0), in: screen) == NSPoint(x: 798, y: 660), "left")
    print("Self-test OK")
}

/// Fingers land and lift in pairs, whatever the gesture
private func testSwipe() {
    let size = VideoSize(width: 1000, height: 2000)
    typealias Touch = (action: ControlMessage.Action, x: Int, y: Int, size: VideoSize, finger: ControlMessage.Finger)
    func touches(_ messages: [ControlMessage]) -> [Touch] {
        messages.map { message in
            guard case let .touch(action, point, size, finger) = message else { preconditionFailure() }
            return (action, point.x, point.y, size, finger)
        }
    }
    /// The first move comes after a rest; then one every 8 ms
    func run(_ x: Int, _ y: Int, rest: Double = 0, _ moves: [(Double, Double)], end: VideoSize? = nil) -> [Touch] {
        var swipe = Swipe(start: VideoPoint(x: x, y: y), size: size, at: 0)
        var sent: [ControlMessage] = [.touch(.down, VideoPoint(x: x, y: y), size, finger: .trackpadA)]
        for (i, move) in moves.enumerated() {
            sent += swipe.move(by: CGVector(dx: move.0, dy: move.1), at: rest + Double(i) * 0.008, scale: 1)
        }
        let all = touches(sent + swipe.lift(in: end ?? size))
        var down: Set<ControlMessage.Finger> = []
        for touch in all {
            switch touch.action {
            case .down: precondition(down.insert(touch.finger).inserted, "already down")
            case .up: precondition(down.remove(touch.finger) != nil, "not down")
            case .move, .cancel: precondition(down.contains(touch.finger), "moved without touching")
            }
        }
        precondition(down.isEmpty, "a finger is still down")
        return all
    }
    func count(_ action: ControlMessage.Action, _ all: [Touch]) -> Int { all.filter { $0.action == action }.count }
    func times(_ n: Int, _ dx: Double, _ dy: Double) -> [(Double, Double)] { Array(repeating: (dx, dy), count: n) }

    precondition(count(.down, run(500, 1000, times(40, -10, 0))) == 1, "a normal swipe turns one page")
    precondition(count(.down, run(500, 1000, times(200, -10, 0))) == 3, "a long one turns more")
    precondition(count(.down, run(500, 1000, times(200, 0, 10))) == 3, "a list scrolls beyond the edge")
    for (dx, dy) in [(-10.0, 0.0), (10, 0), (0, -10), (0, 10)] {
        let carried = run(500, 1000, rest: 0.6, times(200, dx, dy))
        precondition(count(.down, carried) == 1, "never drop an icon at the edge")
        precondition([0, 999].contains(carried.last!.x) || [0, 1999].contains(carried.last!.y), "and reach it")
    }
    let trembling = run(500, 1000, times(70, 0.1, 0) + times(200, -10, 0))
    precondition(count(.down, trembling) == 1, "holding is never perfectly still")
    let drifting = run(100, 1000, times(15, -8, -10) + times(50, 0, -10))
    precondition(count(.move, drifting) == 65 && drifting.last!.y == 350, "a list keeps scrolling along the edge")
    let lifted = run(100, 1000, times(10, -10, 0) + times(60, 0, -10))
    precondition(count(.down, lifted) == 2 && lifted.last!.y < 1000, "after the edge, any movement lands again")

    let turned = VideoSize(width: 2000, height: 1000)
    let last = run(500, 1500, times(10, 0, 5), end: turned).last!
    precondition(last.size == turned && last.y == 999, "lifted on the screen as it is now")
}
