import Foundation

struct VideoPoint: Equatable {
    var x: Int
    var y: Int
}

struct VideoSize: Equatable {
    var width: Int
    var height: Int
}

/// Messages sent to the phone (see app/src/control_msg.c in scrcpy 5.2)
enum ControlMessage {
    enum Action: UInt8 { case down, up, move, cancel }
    // Any distinct values, except -1: the server handles it as a mouse
    enum Finger: Int64 { case mouse = -2, trackpadA = 1, trackpadB = 2 }

    case key(Action, code: UInt32, meta: UInt32)
    case text(String)
    /// Several fingers may touch the screen at the same time
    case touch(Action, VideoPoint, VideoSize, finger: Finger = .mouse)
    /// In wheel notches, positive for right and up
    case scroll(VideoPoint, VideoSize, horizontal: Double, vertical: Double)
    case backOrScreenOn(Action)
    case expandNotifications
    /// Only the light of the screen: Android keeps running, and the video too
    case displayPower(on: Bool)
    /// Set the phone clipboard, then paste it
    case paste(String)

    /// Turns the screen on, and does nothing if it is already on (KEYCODE_WAKEUP)
    static let wakeUp: [ControlMessage] = [.key(.down, code: 224, meta: 0), .key(.up, code: 224, meta: 0)]

    /// KEYCODE_UNKNOWN
    static let emptyKey: [ControlMessage] = [.key(.down, code: 0, meta: 0), .key(.up, code: 0, meta: 0)]

    /// KEYCODE_HOME
    static let home: [ControlMessage] = [.key(.down, code: 3, meta: 0), .key(.up, code: 3, meta: 0)]

    /// KEYCODE_APP_SWITCH
    static let recents: [ControlMessage] = [.key(.down, code: 187, meta: 0), .key(.up, code: 187, meta: 0)]

    // Limits of the server
    static let maxTextLength = 300
    static let maxPasteLength = (1 << 18) - 14

    var bytes: [UInt8] {
        switch self {
        case let .key(action, code, meta):
            return [0, action.rawValue] + be(code) + be(UInt32(0)) + be(meta)
        case let .text(text):
            return [1] + be(UInt32(text.utf8.count)) + text.utf8
        case let .touch(action, point, size, finger):
            let pressure: UInt16 = action == .up ? 0 : 0xffff
            // The buttons are ignored for a finger
            return [2, action.rawValue] + be(finger.rawValue) + position(point, size) + be(pressure) + be(UInt64(0))
        case let .scroll(point, size, horizontal, vertical):
            return [3] + position(point, size) + be(fixed(horizontal)) + be(fixed(vertical)) + be(UInt32(0))
        case let .backOrScreenOn(action):
            return [4, action.rawValue]
        case .expandNotifications:
            return [5]
        case let .displayPower(on):
            return [10, on ? 1 : 0]
        case let .paste(text):
            // Sequence 0: no acknowledgement
            return [9] + be(UInt64(0)) + [1] + be(UInt32(text.utf8.count)) + text.utf8
        }
    }

    /// The messages to type any text. The phone can only type what a physical keyboard
    /// could (ASCII and common accents), so anything else is pasted instead.
    static func typing(_ text: String) -> [ControlMessage] {
        let accents: Set<Unicode.Scalar> = ["\u{300}", "\u{301}", "\u{302}", "\u{303}", "\u{308}"]
        let typeable = text.allSatisfy { character in
            let scalars = Array(String(character).decomposedStringWithCanonicalMapping.unicodeScalars)
            return scalars[0].isASCII && (scalars.count == 1 || scalars.count == 2 && accents.contains(scalars[1]))
        }
        guard typeable, text.utf8.count <= maxTextLength else {
            return text.utf8.count <= maxPasteLength ? [.paste(text)] : []
        }
        // The server expects one character per accented letter
        return [.text(text.precomposedStringWithCanonicalMapping)]
    }

    private func be<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
        withUnsafeBytes(of: value.bigEndian, Array.init)
    }

    private func position(_ point: VideoPoint, _ size: VideoSize) -> [UInt8] {
        be(Int32(point.x)) + be(Int32(point.y)) + be(UInt16(size.width)) + be(UInt16(size.height))
    }

    /// Encode [-16, 16] as a signed 16-bit fixed-point number
    private func fixed(_ value: Double) -> Int16 {
        Int16(min(max(value / 16, -1) * 32768, 32767))
    }
}
