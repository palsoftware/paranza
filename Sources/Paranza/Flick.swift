import Foundation

/// Measures a gesture of the trackpad: how long, how far, and how fast the fingers leave it
struct Flick {
    /// Points per second needed for the shortcuts, chosen in the settings
    static var shortcutSpeed: Double {
        get { UserDefaults.standard.object(forKey: "backSwipeSpeed") as? Double ?? 3000 }
        set { UserDefaults.standard.set(newValue, forKey: "backSwipeSpeed") }
    }
    static let shortcutSpeeds = 0.0...20000.0
    /// Points needed for all the shortcuts, chosen in the settings: a short flick only scrolls
    static var shortcutLength: Double {
        get { UserDefaults.standard.object(forKey: "swipeLength") as? Double ?? 150 }
        set { UserDefaults.standard.set(newValue, forKey: "swipeLength") }
    }
    static let shortcutLengths = 10.0...1000.0
    private static let window = 0.08 // seconds before the end which matter

    let start: TimeInterval
    private var samples: [(time: TimeInterval, delta: CGVector)] = []
    private var total = CGVector.zero
    private static let recoil = 20.0 // points
    private var followed = 0.0 // up and down, without the recoils
    private var progress = 0.0 // since the last change of direction, with its sign
    private var withheld = 0.0 // against that direction, not followed yet

    var length: Double { hypot(total.dx, total.dy) }

    init(start: TimeInterval) { self.start = start }

    mutating func add(_ delta: CGVector, at time: TimeInterval) {
        total.dx += delta.dx
        total.dy += delta.dy
        samples.append((time, delta))
        samples.removeAll { time - $0.time > Self.window }
    }

    func velocity(at end: TimeInterval) -> CGVector {
        let recent = samples.filter { end - $0.time <= Self.window }
        guard let first = recent.first else { return .zero }
        // A minimum duration, so that one or two events alone never look like a fast gesture
        let duration = max(end - first.time, Self.window / 2)
        return CGVector(
            dx: recent.reduce(0) { $0 + $1.delta.dx } / duration, dy: recent.reduce(0) { $0 + $1.delta.dy } / duration)
    }

    /// The phone is tall and the trackpad is not: up and down, the farther the fingers are from where
    /// they started, the more each movement counts, at any speed. Exact at the start, then it grows
    /// as 1 + log(1 + distance / 100). This is its sum, so that going back returns to the same point.
    static func reach(_ distance: Double) -> Double {
        let far = abs(distance)
        return copysign((far + 100) * log(1 + far / 100), distance)
    }

    /// Fingers leaving the trackpad often slip back a little: up and down, a short movement against
    /// the gesture counts for nothing. A longer one goes on from there, without any jump.
    private mutating func withoutRecoil(_ dy: Double) -> Double {
        if dy * progress < 0 {
            withheld += abs(dy)
            let excess = withheld - min(Self.recoil, abs(progress)) // the first movements are no direction yet
            guard excess > 0 else { return 0 }
            withheld = 0
            progress = copysign(excess, dy)
            return progress
        }
        // What slipped back comes first
        let forward = copysign(max(abs(dy) - withheld, 0), dy)
        withheld = max(withheld - abs(dy), 0)
        progress += forward
        return forward
    }

    /// The movement just added, as it must arrive on the phone
    mutating func stretched(_ delta: CGVector) -> CGVector {
        // Sideways, a page follows the fingers: their small movements up and down must stay small
        guard abs(total.dy) > abs(total.dx) else {
            followed += delta.dy
            return delta
        }
        let before = followed
        followed += withoutRecoil(delta.dy)
        return CGVector(dx: delta.dx, dy: Self.reach(followed) - Self.reach(before))
    }

    /// The fingers rested for a moment, without moving: this must not be a tap on the phone.
    /// After a long press, instead, lifting the finger is part of the gesture.
    func onlyRested(until end: TimeInterval) -> Bool {
        end - start < 0.5 && length < 10
    }

    enum Shortcut: CaseIterable { case back, home, notifications, recents }

    /// With two fingers, a fast swipe to any side goes back, as from the two edges of the phone;
    /// up goes home, down opens the notifications. The slower ones still turn pages and scroll lists.
    func shortcut(at end: TimeInterval, speed: Double = shortcutSpeed, length minimum: Double = shortcutLength) -> Shortcut? {
        let velocity = velocity(at: end)
        guard length >= minimum, hypot(velocity.dx, velocity.dy) >= speed else { return nil }
        // Fingers never move straight: the main direction is enough
        return abs(total.dx) > abs(total.dy) ? .back : total.dy < 0 ? .home : .notifications
    }

    /// Three fingers up show the recent apps at any speed. The direction is decided once, after
    /// the length of the other shortcuts; nil if too early. Movement in points of the trackpad.
    static func isThreeFingerSwipeUp(_ movement: CGVector, length: Double = shortcutLength) -> Bool? {
        // For two fingers macOS makes the movement about four times as long
        guard 4 * hypot(movement.dx, movement.dy) >= length else { return nil }
        return -movement.dy > abs(movement.dx)
    }
}
