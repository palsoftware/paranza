// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import Foundation

/// Some keys are shortcuts, but only while the keyboard of Android is closed: otherwise the user is
/// writing. The next keys wait for the answer of the phone, to arrive in order.
final class KeyShortcuts<Event> {
    struct Key {
        let event: Event
        var shortcut: Flick.Shortcut?
        var writes = true
        var repeated = false
        let time: TimeInterval
    }

    var isKeyboardOpen: (_ answer: @escaping (Bool) -> Void) -> Void = { $0(true) }
    var type: (Event) -> Void = { _ in }
    var trigger: (Flick.Shortcut) -> Void = { _ in }
    private var waiting: [Key] = []
    private var asking = false
    private var triggered = false // by the key still held
    private var written = -Double.infinity // when

    /// Chosen in the bar. Without the shortcuts, every key always types.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "keyShortcuts") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "keyShortcuts") }
    }

    static func shortcut(for character: String?) -> Flick.Shortcut? {
        switch character?.lowercased() {
        case " ": .home
        case "\u{7f}": .back // Backspace
        case "n": .notifications
        case "r": .recents
        default: nil
        }
    }

    func press(_ key: Key) {
        waiting.append(key)
        next()
    }

    /// The keyboard may have been closed since the last letter
    func touched() { written = -.infinity }

    private func next() {
        while !asking, let key = waiting.first {
            if key.repeated, triggered {
                waiting.removeFirst()
            } else if let shortcut = key.shortcut, key.time - written > 1 { // no need to ask between two letters
                asking = true
                isKeyboardOpen { [weak self] open in
                    guard let self else { return }
                    asking = false
                    waiting.removeFirst()
                    if open { write(key) } else {
                        triggered = true
                        trigger(shortcut)
                    }
                    next()
                }
            } else {
                waiting.removeFirst()
                write(key)
            }
        }
    }

    private func write(_ key: Key) {
        triggered = false
        written = key.writes ? key.time : -.infinity // Return may close the keyboard
        type(key.event)
    }
}
