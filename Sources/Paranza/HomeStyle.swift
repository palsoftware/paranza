// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import SwiftUI

enum Theme {
    /// The orange of the octopus, dark enough behind white text. All the rest is of the system.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.79, green: 0.29, blue: 0.14, alpha: 1) : NSColor(srgbRed: 0.76, green: 0.27, blue: 0.12, alpha: 1)
    })
}

/// A row with an icon, a title and a detail. The icons have the same width, to align the titles.
struct IconRow: View {
    let icon: String
    let title: String
    let detail: String
    var color = Theme.accent

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(color).frame(width: 22).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What is happening, or what went wrong
struct NoticeRow: View {
    let notice: Phones.Notice
    var pose: MascotLayer.Pose? // the octopus in place of the icon

    var body: some View {
        HStack(spacing: 10) {
            if let pose {
                Mascot(pose: pose).frame(width: 48, height: 40).id(pose)
                    .accessibilityElement().accessibilityLabel(notice.level == .error ? "Error" : "")
            } else if notice.level == .working {
                ProgressView().controlSize(.small)
            } else {
                let (icon, color, name): (String, Color, String) = switch notice.level {
                case .success: ("checkmark.circle.fill", .green, "Done")
                case .warning: ("exclamationmark.triangle.fill", .orange, "Warning")
                case .error: ("xmark.octagon.fill", .red, "Error")
                default: ("info.circle", .secondary, "")
                }
                Image(systemName: icon).foregroundStyle(color).imageScale(.large).accessibilityLabel(name)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.headline)
                if !notice.detail.isEmpty {
                    Text(notice.detail)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What is missing to see the phone: in its window in place of its screen, and in the home
struct PhoneStateView: View {
    let phoneID: String
    let state: PhoneState

    /// The others have only the octopus of the window, which looks for the phone
    static func explains(_ state: PhoneState) -> Bool { !state.mayConnect }

    var body: some View {
        if state == .unpaired(developerOptions: true) {
            PairAgain(phoneID: phoneID)
        } else {
            VStack(spacing: 10) {
                Mascot(pose: pose).frame(width: 144, height: 120).id(pose).accessibilityHidden(true)
                Text(state.title).font(.title3.bold())
                if !state.detail.isEmpty { Text(state.detail).foregroundStyle(.secondary) }
                PhoneStateButton(phoneID: phoneID, state: state).buttonStyle(.borderedProminent).controlSize(.large)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(24)
            .tint(Theme.accent)
        }
    }

    private var pose: MascotLayer.Pose {
        switch state {
        case .waking: .carrying
        case .asking, .unpaired: .pointing
        case .blocked: .fainted
        default: .ready
        }
    }
}

/// What the user can do about it from the Mac, if anything
struct PhoneStateButton: View {
    let phoneID: String
    let state: PhoneState
    @ObservedObject private var phones = Phones.shared

    var body: some View {
        switch state {
        case .ready, .connecting: button("Connect") { phones.connect(phoneID: phoneID) }.disabled(phones.busy)
        case .debuggingOff: button("Connect") { phones.turnOn(phoneID) }
        case .unpaired(true): button("Pair Again") { phones.pairing = .qr }
        default: EmptyView()
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).accessibilityLabel("\(title), \(phones.name(phoneID: phoneID))")
    }
}

/// How to prepare a phone, in the home and in the help
struct SetupGuide: View {
    var body: some View {
        Section("Set up your phone the first time") {
            IconRow(icon: "hammer", title: "Turn on the developer options",
                detail: "In Settings › About phone, touch the build number 7 times. On a Xiaomi, the OS version.")
            IconRow(icon: "wifi", title: "Turn on Wireless debugging",
                detail: "In the developer options, on the same Wi-Fi as this Mac. Then pair with the QR code. It needs Android 11.")
            IconRow(icon: "cable.connector", title: "Or use a cable",
                detail: "Turn on USB debugging instead, plug the phone in, and allow this Mac.")
            IconRow(icon: "hand.tap", title: "On a Xiaomi, Redmi or POCO",
                detail: "Turn on USB debugging (Security settings) too, or you can see the phone but not touch it.")
        }
    }
}

/// The octopus of Paranza
struct Mascot: NSViewRepresentable {
    var pose: MascotLayer.Pose?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let mascot = pose.map(MascotLayer.init) ?? MascotLayer()
        mascot.backgroundColor = nil
        view.layer = mascot // set before wantsLayer: the view hosts this layer
        view.wantsLayer = true
        mascot.start()
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
