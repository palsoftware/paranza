// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import CoreImage.CIFilterBuiltins
import SwiftUI

/// Adds a phone over Wi-Fi: one nearby, with a QR code, with the code of the phone, or by address
struct PairingView: View {
    @ObservedObject private var phones = Phones.shared
    @AppStorage(Phones.reconnectsKey) private var reconnects = true
    @State var mode: Phones.Pairing

    @State private var selection: String?
    @State private var address = ""
    @State private var code = ""
    @State private var firstTime = false // the address is the one shown with the code
    @State private var scanned = false
    @State private var qrName = PairingView.newName()
    @State private var password = PairingView.newPassword()

    private static func newName() -> String { "Paranza-" + UUID().uuidString.prefix(8) }
    private static func newPassword() -> String { String(format: "%06d", Int.random(in: 0..<1_000_000)) }

    private var selected: WirelessEndpoint? {
        phones.candidates.count == 1 ? phones.candidates.first : phones.candidates.first { $0.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(EdgeInsets(top: 18, leading: 22, bottom: 12, trailing: 22))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch mode {
                    case .nearby: nearby
                    case .qr: qr
                    case .code: withCode
                    case .manual: manual
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 22, bottom: 14, trailing: 22))
            }
            .disabled(phones.busy)
            Divider()
            footer.padding(EdgeInsets(top: 13, leading: 22, bottom: 13, trailing: 22))
        }
        .background(Theme.canvas)
        .frame(width: 600, height: 460)
        .onChange(of: mode) { _, mode in
            (code, selection, scanned) = ("", nil, false)
            if phones.pairedHost == nil || mode != .manual { phones.clearNotice() }
            checkScanned()
        }
        .onChange(of: phones.candidates) { checkScanned() }
        .onChange(of: phones.busy) { _, busy in
            guard !busy else { return }
            code = ""
            // A code which did not work is not valid anymore
            if scanned, phones.notice?.level == .error { (qrName, password, scanned) = (Self.newName(), Self.newPassword(), false) }
        }
        .onChange(of: phones.pairedHost) { _, host in
            if let host { (mode, firstTime, address) = (.manual, false, host + ":") }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    SmallLabel("Settings › Developer options › Wireless debugging")
                    Text("Wireless Phones").font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.ink)
                }
                Spacer()
                Button { phones.refresh() } label: { Label("Search Again", systemImage: "arrow.clockwise") }
                    .buttonStyle(PillStyle(height: 30))
            }
            Picker("How to connect", selection: $mode) {
                ForEach(Phones.Pairing.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .disabled(phones.busy)
    }

    // MARK: The four ways

    @ViewBuilder private var nearby: some View {
        Tile(padding: 14) {
            SwitchRow(title: "Connect again to the phones I have paired", on: reconnects) {
                reconnects.toggle()
                phones.schedule()
            }
        }
        let online = phones.online.filter(\.wireless)
        let others = phones.connections.filter { phones.device($0) == nil }
        if online.isEmpty, others.isEmpty {
            Tile(padding: 20) {
                VStack(spacing: 10) {
                    Image(systemName: "wifi").font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.ink2)
                    Text(phones.searching ? "Looking for phones…" : "No phone with Wireless debugging on")
                        .font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.ink)
                    Text("Turn on Wireless debugging in the developer options of the phone, on the same Wi-Fi network as this Mac.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
                    Button("Pair with a QR Code") { mode = .qr }.buttonStyle(PillStyle(main: true)).padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            }
        }
        ForEach(online) { device in
            row(device.name, phones.address(device)) {
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.green)
            }
        }
        ForEach(others) { endpoint in
            row(phones.isKnown(endpoint) ? "Paired phone" : endpoint.service, endpoint.address) {
                Button("Connect") { phones.connect(endpoint) }.buttonStyle(PillStyle(main: true))
            }
        }
    }

    private var qr: some View {
        Tile {
            HStack(spacing: 18) {
                Image(nsImage: qrImage)
                    .interpolation(.none).resizable().scaledToFit()
                    .frame(width: 170, height: 170)
                    .padding(10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("QR code to pair the phone")
                VStack(alignment: .leading, spacing: 10) {
                    Text("Scan it with the phone").font(.system(size: 16, weight: .heavy)).foregroundStyle(Theme.ink)
                    Text("""
                        1. Open **Settings › Developer options › Wireless debugging**
                        2. Turn it on, and touch its name to open its page
                        3. Choose **Pair device with QR code**
                        """)
                        .font(.system(size: 12.5)).lineSpacing(4).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("No developer options? In About phone, touch the build number 7 times. On a Xiaomi, the OS version.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var withCode: some View {
        Tile(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text("In Wireless debugging, choose **Pair device with pairing code**, and keep that window open.")
                    .font(.system(size: 13.5)).foregroundStyle(Theme.ink)
                if phones.candidates.isEmpty {
                    HStack {
                        Text("Waiting for the phone…").font(.system(size: 12.5)).foregroundStyle(Theme.ink2)
                        Spacer()
                        Button("Write the Address") { (mode, firstTime) = (.manual, true) }.buttonStyle(PillStyle(height: 30))
                    }
                }
                ForEach(phones.candidates) { endpoint in
                    HStack {
                        Text(endpoint.address).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button(selected == endpoint ? "Selected" : "Select") { (selection, code) = (endpoint.id, "") }
                            .buttonStyle(PillStyle(height: 28)).disabled(selected == endpoint)
                    }
                }
                HStack {
                    codeField
                    Spacer()
                    pairButton(selected)
                }
            }
        }
    }

    private var manual: some View {
        Tile(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Picker("The phone", selection: $firstTime) {
                    Text("Already paired").tag(false)
                    Text("First time, with a code").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(firstTime ? "The address and port shown together with the code" : "The address and port at the top of the Wireless debugging page")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink)
                TextField("192.168.1.8:37531", text: $address)
                    .textFieldStyle(.roundedBorder).font(.system(size: 13, design: .monospaced)).controlSize(.large)
                    .accessibilityLabel("Address and port")
                HStack {
                    if firstTime { codeField }
                    Spacer()
                    if firstTime {
                        pairButton(WirelessEndpoint.parse(address, kind: .pairing))
                    } else {
                        let endpoint = WirelessEndpoint.parse(address)
                        Button("Connect") { if let endpoint { phones.connect(endpoint) } }
                            .buttonStyle(PillStyle(main: true)).keyboardShortcut(.defaultAction).disabled(endpoint == nil)
                    }
                }
            }
        }
    }

    // MARK: Pieces

    private func row(_ name: String, _ address: String, @ViewBuilder control: () -> some View) -> some View {
        let control = control()
        return Tile(padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: "smartphone").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(address).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                Spacer()
                control
            }
        }
    }

    private var codeField: some View {
        TextField("6-digit code", text: $code)
            .textFieldStyle(.roundedBorder).font(.system(size: 13, design: .monospaced)).controlSize(.large)
            .frame(width: 136)
            .onChange(of: code) { _, value in code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6)) }
    }

    private func pairButton(_ endpoint: WirelessEndpoint?) -> some View {
        Button("Pair and Connect") { if let endpoint { phones.pair(endpoint, code: code) } }
            .buttonStyle(PillStyle(main: true)).keyboardShortcut(.defaultAction)
            .disabled(endpoint == nil || code.count != 6)
    }

    /// The phone which has scanned the code announces itself with the name written in it
    private func checkScanned() {
        guard mode == .qr, !scanned, !phones.busy, let endpoint = phones.candidates.first(where: { $0.service == qrName })
        else { return }
        scanned = true
        phones.pair(endpoint, code: password)
    }

    private var qrImage: NSImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data("WIFI:T:ADB;S:\(qrName);P:\(password);;".utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return NSImage() }
        return NSImage(cgImage: image, size: .zero)
    }

    private var footer: some View {
        HStack {
            NoticeRow(notice: phones.notice ?? hint)
            Spacer(minLength: 8)
            if phones.busy {
                Button("Stop") { phones.cancel() }.buttonStyle(PillStyle(height: 30)).keyboardShortcut(.cancelAction)
            } else {
                if phones.denied {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                    }
                    .buttonStyle(PillStyle(height: 30))
                }
                Button("Done") { phones.pairing = nil }.buttonStyle(PillStyle(height: 30)).keyboardShortcut(.cancelAction)
            }
        }
        .frame(minHeight: 36)
    }

    private var hint: Phones.Notice {
        if phones.denied {
            return .init(.warning, "Paranza cannot look for phones", "Allow it in Privacy & Security › Local Network.")
        }
        if phones.devices.contains(where: { $0.state == .unauthorized }) {
            return .init(.warning, "The phone is asking for your permission", "Unlock it, and allow debugging from this Mac.")
        }
        switch mode {
        case .qr: return .init(.info, "Waiting for the phone to scan the code", "Then Paranza pairs and connects by itself.")
        case .code: return .init(.info, "The code changes every time", "If the phone is not found, write its address.")
        case .manual: return .init(.info, "Write the address as IP:port", "A phone already paired needs no code.")
        case .nearby: return .init(.info, "A phone is paired only once", "The first time, use a QR code or a pairing code.")
        }
    }
}
