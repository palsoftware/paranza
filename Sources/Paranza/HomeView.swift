// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import SwiftUI
import UniformTypeIdentifiers

/// The window with the phones. Each phone opens in the other one.
final class HomeWindow: DropWindow {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Paranza"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(rootView: HomeView())
        setContentSize(NSSize(width: 880, height: 560))
        center()
        setFrameAutosaveName("Home")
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
    @AppStorage(Phones.opensAloneKey) private var opensAlone = true
    @AppStorage("captureAudio") private var audio = true
    @AppStorage("keyShortcuts") private var keys = true

    private var device: Device? { phones.current }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header.padding(.bottom, 4)
                if let device {
                    HStack(alignment: .top, spacing: 12) {
                        phone(device)
                        settings
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    files(device)
                    if phones.online.count > 1 { others(device) }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        waiting
                        guide
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let notice = phones.notice { Tile(padding: 14) { NoticeRow(notice: notice) } }
            }
            .padding(EdgeInsets(top: 40, leading: 26, bottom: 26, trailing: 26))
            .frame(maxWidth: 920)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
        .frame(minWidth: 760, minHeight: 480)
        .ignoresSafeArea()
        .sheet(item: $phones.pairing) { PairingView(mode: $0) }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                SmallLabel(device.map { "Paranza · \($0.link) ready" } ?? "Paranza")
                Text("Your phones").font(.system(size: 26, weight: .heavy)).foregroundStyle(Theme.ink)
            }
            Spacer()
            Button { NSApp.sendAction(#selector(AppDelegate.showSettings), to: nil, from: nil) } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(PillStyle())
            Button { phones.pairing = phones.online.isEmpty && phones.connections.isEmpty ? .qr : .nearby } label: {
                Label("Wireless Phones", systemImage: "wifi")
            }
            .buttonStyle(PillStyle())
        }
    }

    // MARK: With a phone

    private func phone(_ device: Device) -> some View {
        let open = phones.opened == device.phoneID
        return Tile {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        SmallLabel("\(device.link) connected")
                        Text(device.name).font(.system(size: 24, weight: .heavy)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(open ? "Open in its window" : "Ready to open").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink2)
                    }
                    Spacer(minLength: 8)
                    if !device.version.isEmpty {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(device.version).font(.system(size: 48, weight: .heavy).width(.compressed)).foregroundStyle(Theme.ink)
                            SmallLabel("Android")
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button { phones.open(device) } label: {
                        Label(open ? "Show Phone" : "Open Phone", systemImage: open ? "macwindow" : "play.fill")
                    }
                    .buttonStyle(PillStyle(main: true, height: 38))
                    .keyboardShortcut(.defaultAction)
                    if device.wireless {
                        Button("Disconnect") { disconnect(device) }.buttonStyle(PillStyle(height: 38))
                    }
                }
            }
            .frame(minHeight: 150, maxHeight: .infinity)
        }
    }

    private func disconnect(_ device: Device) {
        if phones.opened == device.phoneID { NSApp.sendAction(#selector(AppDelegate.closePhoneWindow), to: nil, from: nil) }
        phones.mayOpenAlone = false
        phones.disconnect(device)
    }

    private var settings: some View {
        Tile {
            VStack(alignment: .leading, spacing: 14) {
                SmallLabel("On this Mac")
                Spacer(minLength: 0)
                SwitchRow(title: "Open the phone as soon as it is found", on: opensAlone) { opensAlone.toggle() }
                SwitchRow(title: "Play the sound of the phone here", on: audio) {
                    NSApp.sendAction(#selector(AppDelegate.toggleAudioCapture), to: nil, from: nil)
                }
                SwitchRow(title: "Keyboard shortcuts", on: keys) {
                    NSApp.sendAction(#selector(AppDelegate.toggleKeyShortcuts), to: nil, from: nil)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 150, maxHeight: .infinity)
        }
    }

    private func files(_ device: Device) -> some View {
        Tile(dashed: true) {
            HStack(spacing: 14) {
                if let transfer = phones.transfer {
                    NoticeRow(notice: transfer)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Drop files or apps here").font(.system(size: 17, weight: .heavy)).foregroundStyle(Theme.ink)
                        Text("Files go to Download › Paranza on the phone, and APKs are installed.")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                    }
                }
                Spacer()
                Button("Choose Files…") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { phones.send(panel.urls, to: device) }
                }
                .buttonStyle(PillStyle())
            }
            .frame(minHeight: 60)
        }
        .overlay {
            if phones.dropping is HomeWindow { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2) }
        }
    }

    private func others(_ device: Device) -> some View {
        Tile(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SmallLabel("Also connected")
                ForEach(phones.online.filter { $0.id != device.id }) { other in
                    HStack {
                        Text("\(other.name) · \(other.link)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("Choose") { phones.chosen = other.id }.buttonStyle(PillStyle(height: 28))
                    }
                }
            }
        }
    }

    // MARK: Without a phone

    private var waiting: some View {
        let asks = phones.devices.contains { $0.state == .unauthorized }
        let text: String = if asks {
            "Unlock the phone, and allow debugging from this Mac."
        } else if let problem = phones.problem {
            problem
        } else if phones.denied {
            "macOS does not let Paranza look for phones. Allow it in Privacy & Security › Local Network."
        } else {
            "A phone already paired connects by itself when its Wireless debugging is on."
        }
        return Tile {
            VStack(alignment: .leading, spacing: 14) {
                Mascot().frame(width: 150, height: 90).frame(maxWidth: .infinity).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(asks ? "The phone is asking for you" : "Waiting for a phone")
                        .font(.system(size: 23, weight: .heavy)).foregroundStyle(Theme.ink)
                    Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { phones.pairing = .qr } label: { Label("Pair with a QR Code", systemImage: "qrcode") }
                    .buttonStyle(PillStyle(main: true, height: 38))
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var guide: some View {
        Tile {
            VStack(alignment: .leading, spacing: 8) {
                SmallLabel("The first time")
                step("1. Turn on the developer options", "In Settings › About phone, touch the build number 7 times. On a Xiaomi, the OS version.")
                step("2. Without a cable", "In the developer options turn on Wireless debugging, on the same Wi-Fi as this Mac. Then pair with the QR code. It needs Android 11.")
                step("Or with a cable", "Turn on USB debugging instead, plug the phone in, and allow this Mac.")
                step("On a Xiaomi, Redmi or POCO", "Turn on USB debugging (Security settings) too, or you can see the phone but not touch it.")
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func step(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(Theme.ink)
            Text(detail).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}
