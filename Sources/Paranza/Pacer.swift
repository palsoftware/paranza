import Foundation

/// Wi-Fi delivers the frames in groups, with pauses in between. Hold them for a moment, to show
/// them at the same pace as on the phone: even motion matters more than the delay.
/// The sound follows the same times, from another thread.
final class Pacer {
    /// Seconds, chosen in the settings. With the default one, almost no frame arrives too late.
    static var buffer: Double {
        get {
            let saved = UserDefaults.standard.object(forKey: "videoBuffer") as? Double ?? 0.12
            return min(max(saved, buffers.lowerBound), buffers.upperBound)
        }
        set { UserDefaults.standard.set(newValue, forKey: "videoBuffer") }
    }
    static let buffers = 0.0...1.0

    /// Follow the Wi-Fi, instead of the buffer chosen in the settings
    static var automatic: Bool {
        get { UserDefaults.standard.object(forKey: "automaticBuffer") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "automaticBuffer") }
    }
    static let automaticBuffers = 0.08...0.5
    private static let window = 10.0

    // Clock of the Mac minus clock of the phone, for the fastest frames of the last two windows:
    // the two clocks drift apart, so older ones do not count
    private var current = Double.infinity
    private var previous = Double.infinity
    private var windowStart = -Double.infinity
    private var last = -Double.infinity // only for the frames
    private var frames = Lateness()
    private var sound = Lateness()
    private var lastSound = -Double.infinity
    private(set) var held = min(max(Pacer.buffer, automaticBuffers.lowerBound), automaticBuffers.upperBound)
    private var lastHeld = Double.infinity
    private var late = 0
    private let lock = NSLock()

    /// When to show a frame, on the clock of the Mac
    /// buffer: only for the self-test
    func showTime(captured: Double, arrived: Double, buffer: Double? = nil) -> Double {
        lock.withLock {
            let offset = offset(captured: captured, arrived: arrived)
            frames.add(arrived - captured - offset)
            follow(at: arrived)
            let time = captured + offset + (buffer ?? currentBuffer)
            if time < arrived { late += 1 }
            // Always in order, and never in the past: macOS would drop the frame
            last = max(time, arrived, last + 0.001)
            return last
        }
    }

    func playTime(captured: Double, arrived: Double, buffer: Double? = nil) -> Double {
        lock.withLock {
            let offset = offset(captured: captured, arrived: arrived)
            sound.add(arrived - captured - offset)
            lastSound = arrived
            follow(at: arrived)
            return captured + offset + (buffer ?? currentBuffer)
        }
    }

    /// late: how many frames so far
    var stats: (buffer: Double, late: Int) { lock.withLock { (currentBuffer, late) } }

    private var currentBuffer: Double { Self.automatic ? held : Self.buffer }

    /// Grow quickly, as frames are being lost, and shrink so slowly that nobody sees it. Not for a small
    /// gain: each time the buffer moves by 60 ms the sound has to jump.
    private func follow(at now: Double) {
        let elapsed = min(max(now - lastHeld, 0), 0.5) // more is a still screen: no leap after it
        lastHeld = now
        let need = max(frames.need, now - lastSound < 1 ? sound.need : 0) + 0.02
        let target = min(max(need, Self.automaticBuffers.lowerBound), Self.automaticBuffers.upperBound)
        if frames.need == 0, sound.need == 0 { return } // nothing measured yet
        if target > held {
            held = min(target, held + elapsed * 0.2)
        } else if frames.isFull, target < held - 0.03 {
            held -= elapsed * 0.01
        }
    }

    private func offset(captured: Double, arrived: Double) -> Double {
        let offset = arrived - captured
        if arrived - windowStart > 2 * Self.window || offset > min(current, previous) + 1 {
            // Nothing recent to compare with, or the clock of the phone stopped while it slept
            (current, previous, windowStart) = (offset, .infinity, arrived)
        } else if arrived - windowStart > Self.window {
            (current, previous, windowStart) = (offset, current, arrived)
        }
        current = min(current, offset)
        return min(current, previous)
    }
}

/// The buffer which would have been enough for almost all of the last packets, counted and not timed:
/// a still screen sends few of them, and says nothing about the next movement
struct Lateness {
    private(set) var need = 0.0
    /// Enough to believe that a smaller buffer would do
    var isFull: Bool { recent.count >= Self.length }
    private static let length = 3000
    private var recent: [Double] = []
    private var added = 0

    mutating func add(_ late: Double) {
        recent.append(late)
        added += 1
        guard added % 60 == 0 else { return }
        recent = recent.suffix(Self.length)
        need = recent.sorted()[recent.count * 99 / 100]
    }
}
