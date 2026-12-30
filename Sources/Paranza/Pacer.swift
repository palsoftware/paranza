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
    private static let window = 10.0

    // Clock of the Mac minus clock of the phone, for the fastest frames of the last two windows:
    // the two clocks drift apart, so older ones do not count
    private var current = Double.infinity
    private var previous = Double.infinity
    private var windowStart = -Double.infinity
    private var last = -Double.infinity // only for the frames
    private let lock = NSLock()

    /// When to show a frame, on the clock of the Mac
    func showTime(captured: Double, arrived: Double, buffer: Double = Pacer.buffer) -> Double {
        // Always in order, and never in the past: macOS would drop the frame
        last = max(captured + offset(captured: captured, arrived: arrived) + buffer, arrived, last + 0.001)
        return last
    }

    func playTime(captured: Double, arrived: Double, buffer: Double = Pacer.buffer) -> Double {
        captured + offset(captured: captured, arrived: arrived) + buffer
    }

    private func offset(captured: Double, arrived: Double) -> Double {
        lock.lock()
        defer { lock.unlock() }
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
