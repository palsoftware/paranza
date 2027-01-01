// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// Paranza, File, Edit, View, Phone, Window and Help, in the order of every app.
///
/// A shortcut here never reaches the phone, where Cmd is the Ctrl of Android. So there are only those
/// which every Mac user expects. For the others, and for the same letters on the phone, there is Ctrl.
enum MainMenu {
    static func make() -> NSMenu {
        let services = NSMenu(title: "Services")
        let window = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize), "m"),
            item("Zoom", #selector(NSWindow.performZoom)),
            .separator(),
            item("Phones", #selector(AppDelegate.showPhones), "0"),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront)),
        ])
        let debug = item("Debug", #selector(AppDelegate.showDebug), "d", [.command, .option, .control])
        debug.isHidden = true // only for who knows the keys
        debug.allowsKeyEquivalentWhenHidden = true
        let help = menu("Help", [item("Paranza Help", #selector(AppDelegate.showHelp)), debug])
        let bar = NSMenu()
        for menu in [
            menu("Paranza", [
                item("About Paranza", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
                item("Support Paranza…", #selector(AppDelegate.openSupportPage)),
                item("Check for Updates…", #selector(AppDelegate.checkForUpdates)),
                .separator(),
                item("Settings…", #selector(AppDelegate.showSettings), ","),
                .separator(),
                submenu(services),
                .separator(),
                item("Hide Paranza", #selector(NSApplication.hide), "h"),
                item("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
                item("Show All", #selector(NSApplication.unhideAllApplications)),
                .separator(),
                item("Quit Paranza", #selector(NSApplication.terminate), "q"),
            ]),
            menu("File", [
                item("Add Phone…", #selector(AppDelegate.addPhone)),
                item("Send Files…", #selector(AppDelegate.sendFiles)),
                item("Install Paranza Companion", #selector(AppDelegate.installCompanion)),
                .separator(),
                item("Close", #selector(NSWindow.performClose), "w"),
            ]),
            // On the phone, PhoneView answers these
            menu("Edit", [
                item("Undo", #selector(PhoneView.undo), "z"),
                item("Redo", #selector(PhoneView.redo), "z", [.command, .shift]),
                .separator(),
                item("Cut", #selector(NSText.cut), "x"),
                item("Copy", #selector(NSText.copy(_:)), "c"),
                item("Paste", #selector(NSText.paste), "v"),
                item("Select All", #selector(NSText.selectAll), "a"),
            ]),
            menu("View", [item("Enter Full Screen", #selector(AppDelegate.toggleFullPhone), "f", [.command, .control])]),
            menu("Phone", [
                shortcut("Back", .back),
                shortcut("Home", .home),
                shortcut("Recent Apps", .recents),
                shortcut("Notifications", .notifications),
                .separator(),
                item("Turn Off Phone Screen", #selector(AppDelegate.toggleDisplay)),
                item("Play Sound on This Mac", #selector(AppDelegate.toggleAudioCapture)),
                item("Keyboard Shortcuts", #selector(AppDelegate.toggleKeyShortcuts), "k"),
            ]),
            window, help,
        ] { bar.addItem(submenu(menu)) }
        NSApp.servicesMenu = services
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        return bar
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.items = items
        return menu
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func shortcut(_ title: String, _ shortcut: Flick.Shortcut) -> NSMenuItem {
        let item = item(title, #selector(AppDelegate.sendShortcut))
        item.representedObject = shortcut
        return item
    }
}
