// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// The app of Paranza for the phone: see companion/
enum Companion {
    static let version = 9 // raise it with every change, and build the app again: companion/build.sh reads it
    static let offerKey = "offerCompanion"
    static let file = Bundle.main.resourceURL!.appendingPathComponent("companion.apk")
    static let package = "it.palsoftware.paranza"
    private static let permission = "android.permission.WRITE_SECURE_SETTINGS"

    static var offers: Bool { UserDefaults.standard.object(forKey: offerKey) as? Bool ?? true }

    enum State { case missing, old, unlinked, ready }

    /// Blocking. Nil when the phone does not answer, or is too old for it.
    static func state(serial: String) -> State? {
        let question = "getprop ro.build.version.sdk; dumpsys package \(package) | grep -E 'versionCode=|\(permission): granted=true'; pm path \(package) | cut -d: -f2 | xargs -r sha256sum; echo ."
        guard let app = try? Data(contentsOf: file), let answer = try? Adb.ask(["-s", serial, "shell", question]), answer.done else { return nil }
        return state(answer.text, app: CompanionLink.hash(app))
    }

    /// Without its permission the app can do nothing. The permission goes only to this same app, as the one of
    /// the QR code: another one counts as missing, and Android checks who signed it when it is installed again.
    static func state(_ answer: String, app: String) -> State? {
        let lines = answer.split(whereSeparator: \.isNewline)
        // Wireless debugging needs Android 11
        guard lines.last == ".", let sdk = lines.first.flatMap({ Int($0) }), sdk >= 30 else { return nil }
        guard lines.contains(where: { $0.contains(permission) }) else {
            return lines.contains { $0.hasPrefix(app + " ") } ? .unlinked : .missing
        }
        let installed = lines.lazy.compactMap { $0.firstMatch(of: #/versionCode=(\d+)/#).flatMap { Int($0.1) } }.first ?? 0
        return installed < version ? .old : .ready
    }

    /// Only adb can give the first one: Android never asks the user. The other one, which only newer phones
    /// have, lets Android show that the app is running.
    static func allow(serial: String) -> [String] {
        ["-s", serial, "shell", "pm grant \(package) android.permission.POST_NOTIFICATIONS 2>/dev/null; pm grant \(package) \(permission)"]
    }

    // For the shell of the phone
    static func pairing(mac: String) -> String { "content call --uri content://\(package) --method pair --arg \(mac)" }
    /// Blocking. What the companion of this phone tells only to adb: see CompanionLink.isReal. Nil without an answer.
    static func proof(serial: String) -> String? {
        guard let answer = try? Adb.ask(["-s", serial, "shell", "content call --uri content://\(package) --method proof"]), answer.done else { return nil }
        return answer.text.firstMatch(of: #/proof=([0-9a-f]{32})\b/#).map { String($0.1) } ?? ""
    }
    static let startLink = "am start-foreground-service -n \(package)/.Link"

    /// A sheet, so the phone goes on behind it
    @MainActor static func offer(_ state: State, over window: NSWindow, phone: String, install: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = "Do you want to \(state == .old ? "update" : "install") Paranza Companion on \(phone)?"
        alert.informativeText = "Keep the phone at hand: it may ask you to confirm, only for a few seconds."
        alert.addButton(withTitle: "Yes")
        alert.addButton(withTitle: "No").keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask me again"
        alert.window.preventsApplicationTerminationWhenModal = false
        alert.beginSheetModal(for: window) { answer in
            if alert.suppressionButton?.state == .on { UserDefaults.standard.set(false, forKey: offerKey) }
            if answer == .alertFirstButtonReturn { install() }
        }
    }
}
