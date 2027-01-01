// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import Foundation

/// The finger driven by the trackpad: turns the movements into touches, in video coordinates
struct Swipe {
    let start: VideoPoint
    private let size: VideoSize
    private let startTime: TimeInterval
    private var x: Double
    private var y: Double
    private var finger: ControlMessage.Finger
    private(set) var held = false // a long press: the finger may be carrying something
    private var gap = 0.0 // still to move before touching again; meanwhile no finger is down
    private(set) var travelled = CGVector.zero // by the fingers of the user, in points, without any edge

    init(start: VideoPoint, size: VideoSize, at time: TimeInterval, finger: ControlMessage.Finger = .trackpadA) {
        (self.start, self.size, startTime, self.finger) = (start, size, time, finger)
        (x, y) = (Double(start.x), Double(start.y))
    }

    var point: VideoPoint { VideoPoint(x: Int(x), y: Int(y)) }
    var touches: Bool { gap <= 0 }

    /// scale: from points to pixels of the video
    mutating func move(by delta: CGVector, at time: TimeInterval, scale: Double) -> [ControlMessage] {
        guard delta != .zero else { return [] }
        if time - startTime >= 0.5, hypot(travelled.dx, travelled.dy) < 10 { held = true }
        travelled.dx += delta.dx
        travelled.dy += delta.dy
        let (width, height) = (Double(size.width), Double(size.height))
        if !touches {
            gap -= hypot(delta.dx, delta.dy) * scale
            return touches ? [touch(.down)] : []
        }
        func runsOut(_ position: Double, from start: Int, by delta: Double, in side: Double) -> Bool {
            // Distance to the edge the finger is moving to: now, and from where the gesture started
            let left = delta < 0 ? position : side - position
            let room = delta < 0 ? Double(start) : side - Double(start)
            return delta != 0 && left - abs(delta) * scale < side / 50 && room > side / 16
        }
        var messages: [ControlMessage] = []
        if held {
            // Another finger would drop what this one carries: stop at the edge, like a real one
        } else if abs(travelled.dx) > abs(travelled.dy), runsOut(x, from: start.x, by: delta.dx, in: width) {
            // Android turns only one page for each touch: lift, and touch again a bit later, or
            // a normal swipe would turn two
            let up = touch(.up)
            (x, y) = (Double(start.x), Double(start.y))
            gap = width / 4
            return [up]
        } else if runsOut(y, from: start.y, by: delta.dy, in: height) {
            // No more room: put another finger where the gesture started, then lift this one.
            // The view keeps scrolling with the new finger, without any jump or inertia.
            let up = touch(.up)
            finger = finger == .trackpadA ? .trackpadB : .trackpadA
            y = Double(start.y)
            messages = [touch(.down), up]
        }
        x = min(max(x + delta.dx * scale, 0), width - 1)
        y = min(max(y + delta.dy * scale, 0), height - 1)
        return messages + [touch(.move)]
    }

    /// The finger may have moved the page
    mutating func putBack() -> [ControlMessage] {
        (x, y) = (Double(start.x), Double(start.y))
        return touches ? [touch(.move)] : []
    }

    /// The size of the video now: the server ignores any other, and the finger would stay down
    func lift(in current: VideoSize?) -> [ControlMessage] { touches ? [touch(.up, in: current)] : [] }

    /// Without any tap or inertia. Android ignores the second message, but the server needs it to
    /// forget the finger.
    func cancel(in current: VideoSize?) -> [ControlMessage] {
        touches ? [touch(.cancel, in: current), touch(.up, in: current)] : []
    }

    private func touch(_ action: ControlMessage.Action, in current: VideoSize? = nil) -> ControlMessage {
        let size = current ?? size
        return .touch(action, VideoPoint(x: min(point.x, size.width - 1), y: min(point.y, size.height - 1)), size, finger: finger)
    }
}
