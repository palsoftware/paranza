// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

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
    /// The phone sees a physical keyboard until the server ends. It never types: the text goes with
    /// the other messages, in the layout of the Mac.
    case plugKeyboard(name: String)
    /// Set the phone clipboard, then paste it if the user has asked for it now. The phone sends the
    /// number back; 0 for none
    case clipboard(String, SharedClipboard.Use, number: UInt64 = 0)
    /// Ask for the text in the clipboard. Only for a server which does not send it at every change
    case readClipboard
    /// Press Copy or Cut on the phone: the text comes back when its clipboard changes
    case copy(cut: Bool)

    /// Turns the screen on, and does nothing if it is already on (KEYCODE_WAKEUP)
    static let wakeUp: [ControlMessage] = [.key(.down, code: 224, meta: 0), .key(.up, code: 224, meta: 0)]

    /// KEYCODE_UNKNOWN
    static let emptyKey: [ControlMessage] = [.key(.down, code: 0, meta: 0), .key(.up, code: 0, meta: 0)]

    /// KEYCODE_HOME
    static let home: [ControlMessage] = [.key(.down, code: 3, meta: 0), .key(.up, code: 3, meta: 0)]

    /// KEYCODE_APP_SWITCH
    static let recents: [ControlMessage] = [.key(.down, code: 187, meta: 0), .key(.up, code: 187, meta: 0)]

    /// The HID description of a standard keyboard (see app/src/hid/hid_keyboard.c in scrcpy)
    private static let keyboardDescriptor: [UInt8] = [
        0x05, 0x01, 0x09, 0x06, 0xa1, 0x01, // a keyboard
        0x05, 0x07, 0x19, 0xe0, 0x29, 0xe7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02, // modifiers
        0x75, 0x08, 0x95, 0x01, 0x81, 0x01, // reserved
        0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x75, 0x01, 0x95, 0x05, 0x91, 0x02, // lights
        0x75, 0x03, 0x95, 0x01, 0x91, 0x01, // padding
        0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x15, 0x00, 0x25, 0x65, 0x75, 0x08, 0x95, 0x06, 0x81, 0x00, // keys
        0xc0,
    ]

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
        case let .plugKeyboard(name):
            let name = Array(name.utf8)
            // Its number, no vendor, then a product: without one, a new name is a new keyboard to Android
            let device: [UInt8] = [0, 1, 0, 0, 0, 1]
            let head: [UInt8] = [12] + device + [UInt8(name.count)] + name
            return head + be(UInt16(Self.keyboardDescriptor.count)) + Self.keyboardDescriptor
        case let .clipboard(text, use, number):
            let paste = use == .pasted || use == .typed
            return [9] + be(number) + [paste ? 1 : 0] + be(UInt32(text.utf8.count)) + text.utf8
        case .readClipboard:
            return [8, 0]
        case let .copy(cut):
            return [8, cut ? 2 : 1]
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
            return text.utf8.count <= maxPasteLength ? [.clipboard(text, .typed)] : []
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

enum ClipboardNews: Equatable {
    case copied(String) // on the phone, or a text of ours which comes back
    case received(UInt64) // the text with this number
}

/// The next news about the clipboard, among the messages which come back from the server (see
/// app/src/device_msg.c in scrcpy 5.2); nil once disconnected
func nextClipboardNews(_ read: (Int) -> [UInt8]?) -> ClipboardNews? {
    func number(_ length: Int) -> Int? { read(length)?.reduce(0) { $0 << 8 | Int($1) } }
    while let type = number(1) {
        switch type {
        case 0:
            guard let length = number(4), length <= 1 << 18, let text = read(length) else { return nil }
            return .copied(String(decoding: text, as: UTF8.self))
        case 1:
            return number(8).map { .received(UInt64($0)) }
        case 2: // the lights of the keyboard
            guard read(2) != nil, let length = number(2), read(length) != nil else { return nil }
        default: return nil
        }
    }
    return nil
}
