// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// Paranza is free: who wants to can support it on Ko-fi
enum Support {
    private static let askedKey = "askedForSupport"

    static func openPage() { NSWorkspace.shared.open(URL(string: "https://ko-fi.com/palsoftware")!) }

    /// Only once, whatever the answer: then it is in the Paranza menu
    @MainActor static func askOnce(over window: NSWindow) {
        guard !UserDefaults.standard.bool(forKey: askedKey), window.isVisible, window.attachedSheet == nil else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        let alert = NSAlert()
        alert.messageText = "Do you like Paranza?"
        alert.informativeText = "It is free, and complete for everybody. If you want, you can support it on Ko-fi. "
            + "Paranza will not ask you again: you can always find this in the Paranza menu."
        alert.addButton(withTitle: "Support on Ko-fi")
        alert.addButton(withTitle: "No Thanks").keyEquivalent = "\u{1b}"
        alert.window.preventsApplicationTerminationWhenModal = false
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { openPage() } }
    }
}
