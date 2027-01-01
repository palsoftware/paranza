// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AVFoundation

/// While it lasts, the sound of the phone plays on the Mac and not on the phone
final class AudioCapture {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "captureAudio") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "captureAudio") }
    }

    private let lock = NSLock()
    private var socket: Int32?
    private var stopped = false

    init(_ phone: Phone) { Thread.detachNewThread { self.run(phone) } }

    func stop() {
        lock.withLock {
            stopped = true
            if let socket { shutdown(socket, SHUT_RDWR) }
        }
    }

    private func run(_ phone: Phone) {
        guard let sound = Sound(), let socket = phone.openSound() else { return }
        lock.withLock { if !stopped { self.socket = socket } }
        defer {
            lock.withLock { self.socket = nil } // the number may be reused once closed
            close(socket)
            sound.stop()
        }
        // Before Android 11 the phone answers that it cannot
        guard lock.withLock({ !stopped }), Phone.read(socket, 4) == Sound.codec else { return }
        while let header = Phone.read(socket, PacketHeader.length).flatMap(PacketHeader.init),
            case let .media(size, captured) = header, let packet = Phone.read(socket, size) {
            guard captured > 0 else { continue } // the first one is only the configuration
            let arrived = CMClockGetTime(CMClockGetHostTimeClock()).seconds
            sound.play(packet, captured: captured, showAt: phone.pacer.playTime(captured: captured, arrived: arrived))
        }
    }
}

/// Plays the packets in time with the picture
final class Sound {
    /// The numbers which scrcpy uses for Opus: always 48 kHz, stereo, in packets of 20 ms
    static let codec = Array("opus".utf8)
    static let packetDuration = 0.02

    private var renderer = AVSampleBufferAudioRenderer()
    private var synchronizer = AVSampleBufferRenderSynchronizer()
    private var timeline = Timeline()
    private var lastMove = -Double.infinity
    private let clock = CMClockGetHostTimeClock()
    private let format: CMAudioFormatDescription

    init?() {
        var opus = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(48000 * Self.packetDuration), mBytesPerFrame: 0, mChannelsPerFrame: 2,
            mBitsPerChannel: 0, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &opus, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format)
        guard let format else { return nil }
        self.format = format
        start()
    }

    private func start() {
        synchronizer.delaysRateChangeUntilHasSufficientMediaData = false // it would lose the picture
        synchronizer.addRenderer(renderer)
    }

    /// showAt: on the clock of the Mac, like the frames captured in the same moment
    func play(_ packet: [UInt8], captured: Double, showAt: Double) {
        if renderer.status == .failed { // the output of the Mac may have changed
            (renderer, synchronizer) = (AVSampleBufferAudioRenderer(), AVSampleBufferRenderSynchronizer())
            lastMove = -.infinity
            start()
        }
        let time = timeline.time(captured: captured)
        let now = CMClockGetTime(clock).seconds
        let planned = synchronizer.rate == 1 ? now + time - synchronizer.currentTime().seconds : nil
        if let start = Self.move(planned: planned, showAt: showAt, now: now, last: lastMove) {
            lastMove = now
            synchronizer.setRate(1, time: Self.cmTime(time), atHostTime: Self.cmTime(start))
        }
        guard let sample = makeSampleBuffer(packet, format, Self.cmTime(time), duration: Self.cmTime(Self.packetDuration))
        else { return }
        renderer.enqueue(sample)
    }

    /// When to play a packet instead of when planned (nil: not playing yet), or nil to leave the sound
    /// where it is. Moving it is heard, so only when the difference would be heard too. It also takes
    /// longer than a packet lasts: doing it for each one, after a pause of the Wi-Fi, the sound would
    /// be later and later, and never come back. So never in the past, and at most once per second.
    static func move(planned: Double?, showAt: Double, now: Double, last: Double) -> Double? {
        let start = max(showAt, now + 0.05)
        guard now - last >= 1 else { return nil }
        if let planned, abs(planned - showAt) <= 0.06 || abs(planned - start) <= 0.06 { return nil }
        return start
    }

    func stop() {
        synchronizer.setRate(0, time: .invalid)
        renderer.flush()
    }

    private static func cmTime(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48000) }

    /// The phone tells when each packet was recorded, with small errors, which would be heard as
    /// clicks: so put each packet right after the one before, unless something is missing
    struct Timeline {
        private var next = -Double.infinity

        mutating func time(captured: Double) -> Double {
            let time = abs(captured - next) < 0.05 ? next : captured
            next = time + Sound.packetDuration
            return time
        }
    }
}
