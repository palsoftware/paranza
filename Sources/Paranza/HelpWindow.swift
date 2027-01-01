// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import SwiftUI

/// The gestures and the keys, which cannot be seen on the phone, and how to prepare one
final class HelpWindow: NSWindow {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = "Paranza Help"
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(rootView: HelpView())
        setContentSize(NSSize(width: 500, height: 600))
        center()
        setFrameAutosaveName("Help")
    }
}

private struct HelpView: View {
    var body: some View {
        Form {
            Section("On the trackpad") {
                row("Touch", "Click")
                row("Scroll or turn a page", "Two fingers")
                row("Hold", "Two fingers, still")
                row("Back", "Two fingers fast to a side, or right-click")
                row("Home", "Two fingers fast up")
                row("Notifications", "Two fingers fast down")
                row("Recent apps", "Three fingers up")
            }
            Section("On the keyboard, while you are not writing") {
                row("Home", "Space")
                row("Back", "Backspace")
                row("Notifications", "N")
                row("Recent apps", "R")
            }
            Section("Around the phone") {
                row("Move, close, sound, screen off", "Pointer to the top edge")
                row("Back", "Pointer to the left edge")
                row("Recent apps", "Pointer to the right edge")
                row("Home", "Pointer to the bottom edge")
            }
            SetupGuide()
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 300)
        .tint(Theme.accent)
    }

    private func row(_ what: String, _ how: String) -> some View { LabeledContent(what, value: how) }
}
