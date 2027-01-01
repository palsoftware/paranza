import AppKit

/// The small app for the phone which turns Wireless debugging on again after a restart: see companion/
enum Companion {
    static let offerKey = "offerCompanion"
    static let file = Bundle.main.resourceURL!.appendingPathComponent("companion.apk")
    private static let package = "it.palsoftware.paranza"
    private static let permission = "android.permission.WRITE_SECURE_SETTINGS"

    static var offers: Bool { UserDefaults.standard.object(forKey: offerKey) as? Bool ?? true }

    /// Blocking. Without its permission the app can do nothing: then it counts as missing.
    static func isMissing(serial: String) -> Bool {
        let question = "getprop ro.build.version.sdk; dumpsys package \(package) | grep '\(permission): granted=true'; echo ."
        guard let answer = try? Adb.ask(["-s", serial, "shell", question]), answer.done else { return false }
        return isMissing(answer.text)
    }

    static func isMissing(_ answer: String) -> Bool {
        let lines = answer.split(whereSeparator: \.isNewline)
        // Wireless debugging needs Android 11
        guard lines.last == ".", let sdk = lines.first.flatMap({ Int($0) }), sdk >= 30 else { return false }
        return lines.count == 2
    }

    /// Only adb can give it: Android never asks the user
    static func allow(serial: String) -> [String] { ["-s", serial, "shell", "pm", "grant", package, permission] }

    /// A sheet, so the phone goes on behind it
    @MainActor static func offer(over window: NSWindow, phone: String, install: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = "Do you want to install Paranza Companion on \(phone)?"
        alert.informativeText = """
            When the phone restarts, Android turns off Wireless debugging. Open this small app on the phone \
            to turn it on again, and Paranza connects by itself.

            Keep the phone at hand: it may ask you to confirm, only for a few seconds.
            """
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
