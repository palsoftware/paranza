// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import CoreMedia
import Foundation

/// Difference between two clocks, from the time of some round trips
struct ClockSync {
    private var samples: [(trip: Double, offset: Double)] = []
    private var best: (trip: Double, offset: Double)? { samples.min { $0.trip < $1.trip } }

    /// Add to a time of the Mac to have the time of the phone
    var offset: Double? { best?.offset }
    var error: Double? { best.map { $0.trip / 2 } }

    mutating func add(sent: Double, received: Double, remote: Double) {
        samples.append((received - sent, remote - (sent + received) / 2))
        if samples.count > 20 { samples.removeFirst() } // the clocks drift apart
    }
}

/// Tells the "delay" page of the Playground when the touches are made, and when they are seen here.
/// DelayView.java describes the messages.
final class DelayMeter {
    private weak var phone: Phone?
    private let queue = DispatchQueue(label: "delay") // for everything below
    private var socket: Int32?
    private var stopped = false
    private var isActive = false
    private var clocks = ClockSync()
    private var pings = 0
    private var frames: [(captured: Double, shown: Double)] = []
    private var drawn: [(touch: String, time: Double)] = []

    /// Never keep the phone busy while nobody uses it
    var active: Bool {
        get { queue.sync { isActive } }
        set { queue.async { self.isActive = newValue } }
    }

    init(_ phone: Phone) {
        self.phone = phone
        Thread.detachNewThread { [weak self] in
            // The page may be opened, and closed, at any time
            while let self, !self.queue.sync(execute: { self.stopped }) {
                if self.active, let fd = self.phone?.open(localSocket: "paranza-playground") { self.talk(fd) }
                sleep(2)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            if let socket { shutdown(socket, SHUT_RDWR) }
        }
    }

    func touched(at time: TimeInterval) {
        queue.async { [self] in
            if let offset = clocks.offset { send("down \(Self.nanoseconds(time + offset))") }
        }
    }

    func frame(captured: Double, shown: Double) {
        queue.async { [self] in
            guard socket != nil else { return }
            frames.append((captured, shown))
            if frames.count > 60 { frames.removeFirst() }
            findTouches()
        }
    }

    /// The first frame captured after the phone has drawn the touch is the one which shows it
    private func findTouches() {
        guard let offset = clocks.offset else { return }
        drawn.removeAll { touch, time in
            guard let frame = frames.first(where: { $0.captured >= time }) else { return false }
            send("seen \(touch) \(Self.nanoseconds(frame.shown + offset))")
            return true
        }
    }

    private func talk(_ fd: Int32) {
        queue.sync {
            (clocks, pings, frames, drawn) = (ClockSync(), 0, [], [])
            socket = stopped ? nil : fd
            ping()
        }
        var line: [UInt8] = []
        var byte: UInt8 = 0
        while recv(fd, &byte, 1, 0) == 1 {
            if byte != 10 { line.append(byte); continue }
            let received = Self.now
            let words = String(decoding: line, as: UTF8.self).split(separator: " ").map(String.init)
            line = []
            if words.count == 3, let time = Double(words[2]) {
                queue.async { self.handle(words[0], words[1], time / 1e9, received) }
            }
        }
        queue.sync { socket = nil }
        close(fd)
    }

    private func handle(_ message: String, _ id: String, _ time: Double, _ received: Double) {
        if message == "pong", let sent = Double(id) {
            clocks.add(sent: sent, received: received, remote: time)
            pings += 1
            if let error = clocks.error { send("clock \(Self.nanoseconds(error))") }
            queue.asyncAfter(deadline: .now() + (pings < 10 ? 0.05 : 1)) { [weak self] in self?.ping() }
        } else if message == "drawn" {
            drawn.append((id, time))
            findTouches()
        }
    }

    private func ping() {
        guard socket != nil else { return }
        if isActive { return send("ping \(Self.now)") }
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.ping() }
    }

    private func send(_ line: String) {
        guard let socket else { return }
        let bytes = Array((line + "\n").utf8)
        _ = Darwin.send(socket, bytes, bytes.count, 0) // the reader notices a disconnection
    }

    /// The same clock as the events and the frames
    private static var now: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
    private static func nanoseconds(_ seconds: Double) -> Int { Int(seconds * 1e9) }
}
