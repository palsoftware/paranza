// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import SwiftUI

/// The window with the phones. Each phone opens in the other one.
final class HomeWindow: DropWindow {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        title = "Phones"
        toolbarStyle = .unified
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true // its item is always there, also when it is closed
        let content = NSHostingController(rootView: HomeView())
        content.sceneBridgingOptions = .toolbars // the button of the SwiftUI view goes in the bar of this window
        contentViewController = content
        setContentSize(NSSize(width: 560, height: 520))
        center()
        setFrameAutosaveName("Phones")
        receiver = { Phones.shared.current }
        acceptFiles()
    }

    /// Or the app could not quit while pairing
    override func beginSheet(_ sheet: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        sheet.preventsApplicationTerminationWhenModal = false
        super.beginSheet(sheet, completionHandler: completionHandler)
    }
}

struct HomeView: View {
    @ObservedObject private var phones = Phones.shared

    var body: some View {
        Form {
            if let device = phones.current {
                phone(device)
                notice
                if phones.online.count > 1 || !phones.available.isEmpty { others(device) }
                files
            } else if !phones.available.isEmpty, phones.problem == nil, !asks {
                available
                notice
            } else {
                waiting
                notice
                SetupGuide()
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 360)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { phones.addPhone() } label: { Label("Add Phone", systemImage: "plus") }.help("Add a phone over Wi-Fi")
            }
        }
        .sheet(item: $phones.pairing) { PairingView(mode: $0) }
        .tint(Theme.accent)
    }

    @ViewBuilder private var notice: some View {
        if let notice = phones.notice { Section { NoticeRow(notice: notice) } }
    }

    // MARK: With a phone

    private func phone(_ device: Device) -> some View {
        let open = phones.opened == device.phoneID
        return Section {
            row(device.name, Self.detail(device), Theme.accent) {
                if device.wireless { Button("Disconnect") { disconnect(device) } }
                Button(open ? "Show" : "Open") { phones.open(device) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .accessibilityLabel(open ? "Show \(device.name)" : "Open \(device.name)")
            }
        }
    }

    private func row(_ name: String, _ detail: String, _ color: Color, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "smartphone").font(.largeTitle).imageScale(.large).foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.title2.bold()).lineLimit(2)
                Text(detail).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(content: buttons).controlSize(.large).fixedSize()
        }
        .padding(.vertical, 8)
    }

    private static func detail(_ device: Device) -> String {
        (device.wireless ? "Connected over Wi-Fi" : "Connected with the cable") + (device.version.isEmpty ? "" : " · Android \(device.version)")
    }

    private func disconnect(_ device: Device) {
        if phones.opened == device.phoneID { NSApp.sendAction(#selector(AppDelegate.closePhoneWindow), to: nil, from: nil) }
        phones.mayOpenAlone = false
        phones.disconnect(device)
    }

    private func others(_ device: Device) -> some View {
        Section("Other phones") {
            ForEach(phones.online.filter { $0.id != device.id }) { other in
                HStack {
                    IconRow(icon: "smartphone", title: other.name, detail: Self.detail(other), color: .secondary)
                    Spacer()
                    Button("Select") { phones.chosen = other.id }.accessibilityLabel("Select \(other.name)")
                }
            }
            ForEach(phones.available) { endpoint in
                HStack {
                    IconRow(icon: "smartphone", title: phones.name(endpoint), detail: Self.ready, color: .secondary)
                    Spacer()
                    connect(endpoint)
                }
            }
        }
    }

    private var files: some View {
        Section("Send to the phone") {
            VStack(spacing: 6) {
                if let transfer = phones.transfer {
                    NoticeRow(notice: transfer)
                } else {
                    Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("Drop files or apps here").font(.headline)
                    Text("Files go to Download › Paranza, and APKs are installed.").font(.callout).foregroundStyle(.secondary)
                }
                Button("Choose Files…") { NSApp.sendAction(#selector(AppDelegate.sendFiles), to: nil, from: nil) }.padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 116)
            .padding(.vertical, 8)
            .listRowBackground(phones.dropping is HomeWindow ? Theme.accent.opacity(0.2) : nil)
        }
    }

    // MARK: Without a phone

    private static let ready = "Available over Wi-Fi"
    private var asks: Bool { phones.devices.contains { $0.state == .unauthorized } }

    private var available: some View {
        Section {
            ForEach(phones.available) { endpoint in
                row(phones.name(endpoint), Self.ready, .secondary) {
                    connect(endpoint).buttonStyle(.borderedProminent)
                        .keyboardShortcut(endpoint == phones.available.first ? .defaultAction : nil)
                }
            }
        }
    }

    private func connect(_ endpoint: WirelessEndpoint) -> some View {
        Button("Connect") { phones.connect(endpoint) }
            .disabled(phones.busy).accessibilityLabel("Connect \(phones.name(endpoint))")
    }

    private var waiting: some View {
        let text: String = if asks {
            "Unlock the phone, and allow debugging from this Mac."
        } else if let problem = phones.problem {
            problem
        } else if phones.denied {
            "macOS does not let Paranza look for phones. Allow it in Privacy & Security › Local Network."
        } else {
            "A phone already paired connects by itself when its Wireless debugging is on."
        }
        return Section {
            VStack(spacing: 8) {
                Mascot(pose: asks ? nil : .searching).frame(width: 192, height: 80).id(asks).accessibilityHidden(true)
                Text(asks ? "The Phone Is Asking for You" : "Waiting for a Phone").font(.title2.bold())
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button { phones.pairing = .qr } label: { Label("Pair with a QR Code", systemImage: "qrcode") }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction).padding(.top, 6)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}
