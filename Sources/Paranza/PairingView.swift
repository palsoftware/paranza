// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import CoreImage.CIFilterBuiltins
import SwiftUI

/// Adds a phone over Wi-Fi: one nearby, with a QR code, with the code of the phone, or by address
struct PairingView: View {
    @ObservedObject private var phones = Phones.shared
    @State var mode: Phones.Pairing

    @State private var selection: String?
    @State private var address = ""
    @State private var code = ""
    @State private var firstTime = false // the address is the one shown with the code

    private var selected: WirelessEndpoint? {
        phones.candidates.count == 1 ? phones.candidates.first : phones.candidates.first { $0.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding([.horizontal, .top], 20)
            Form {
                switch mode {
                case .nearby: nearby
                case .qr: qr
                case .code: withCode
                case .manual: manual
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden) // or it is lighter than the rest of the sheet
            .disabled(phones.busy)
            Divider()
            footer.padding(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
        }
        .frame(width: 680, height: 540)
        .tint(Theme.accent)
        .onChange(of: mode) { _, mode in
            (code, selection) = ("", nil)
            if phones.pairedHost == nil || mode != .manual { phones.clearNotice() }
        }
        .onChange(of: phones.busy) { _, busy in if !busy { code = "" } }
        .onChange(of: phones.pairedHost) { _, host in
            if let host { (mode, firstTime, address) = (.manual, false, host + ":") }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Add a Phone").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { phones.refresh() } label: { Label("Search Again", systemImage: "arrow.clockwise") }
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
        let online = phones.online.filter(\.wireless)
        let others = phones.connections.filter { phones.device($0) == nil }
        if online.isEmpty, others.isEmpty {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "wifi").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(phones.searching ? "Looking for phones…" : "No phone with Wireless debugging on").font(.headline)
                    Text("Turn on Wireless debugging in the developer options of the phone, on the same Wi-Fi network as this Mac.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Pair with a QR Code") { mode = .qr }.padding(.top, 4)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        } else {
            Section {
                ForEach(online) { device in
                    HStack {
                        IconRow(icon: "smartphone", title: device.name, detail: phones.address(device))
                        Spacer()
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
                ForEach(others) { endpoint in
                    let name = phones.name(endpoint)
                    HStack {
                        IconRow(icon: "smartphone", title: name, detail: endpoint.address)
                        Spacer()
                        Button("Connect") { phones.connect(endpoint) }.accessibilityLabel("Connect \(name), \(endpoint.address)")
                    }
                }
            }
        }
    }

    private var qr: some View {
        Section {
            HStack(spacing: 18) {
                PairingCode().layoutPriority(1) // or the text takes half of the space
                VStack(alignment: .leading, spacing: 10) {
                    Text("Scan it with the phone").font(.headline)
                    Text("""
                        1. Open **Settings › Developer options › Wireless debugging**
                        2. Turn it on, and touch its name to open its page
                        3. Choose **Pair device with QR code**
                        """)
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    Text("No developer options? In About phone, touch the build number 7 times. On a Xiaomi, the OS version.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var withCode: some View {
        Section {
            if phones.candidates.isEmpty {
                LabeledContent("Waiting for the phone…") {
                    Button("Write the Address") { (mode, firstTime) = (.manual, true) }
                }
            } else {
                Picker("Phone", selection: Binding(get: { selected?.id }, set: { (selection, code) = ($0, "") })) {
                    if selected == nil { Text("Choose").tag(String?.none) }
                    ForEach(phones.candidates) { Text($0.address).tag(String?.some($0.id)) }
                }
            }
            codeField
            pairButton(selected)
        } header: {
            Text("In Wireless debugging, choose “Pair device with pairing code”, and keep that window open.")
                .font(.body).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var manual: some View {
        Section {
            Picker("The phone is", selection: $firstTime) {
                Text("Already paired").tag(false)
                Text("New, with a code").tag(true)
            }
            TextField("Address and port", text: $address, prompt: Text("192.168.1.8:37531")).monospacedDigit()
            if firstTime {
                codeField
                pairButton(WirelessEndpoint.parse(address, kind: .pairing))
            } else {
                let endpoint = WirelessEndpoint.parse(address)
                mainButton("Connect") { if let endpoint { phones.connect(endpoint) } }.disabled(endpoint == nil)
            }
        } footer: {
            Text(firstTime ? "They are shown together with the code." : "They are at the top of the Wireless debugging page.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Pieces

    private var codeField: some View {
        TextField("Pairing code", text: $code, prompt: Text("6 digits")).monospacedDigit()
            .onChange(of: code) { _, value in code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6)) }
    }

    private func pairButton(_ endpoint: WirelessEndpoint?) -> some View {
        mainButton("Pair and Connect") { if let endpoint { phones.pair(endpoint, code: code) } }
            .disabled(endpoint == nil || code.count != 6)
    }

    private func mainButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var footer: some View {
        HStack {
            NoticeRow(notice: phones.notice ?? hint)
            Spacer(minLength: 8)
            if phones.busy {
                Button("Stop") { phones.cancel() }.keyboardShortcut(.cancelAction)
            } else {
                if phones.denied {
                    Button("Open System Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                    }
                }
                Button("Done") { phones.pairing = nil }.keyboardShortcut(.cancelAction)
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

/// A QR code which pairs the phone that scans it: in the sheet, in the home, and in the window of a phone which
/// does not know this Mac anymore
struct PairingCode: View {
    @ObservedObject private var phones = Phones.shared
    @State private var scanned = false
    @State private var name = Self.newName()
    @State private var password = Self.newPassword()

    private static func newName() -> String { "Paranza-" + random(4) }
    private static func newPassword() -> String { random(10) }
    /// Together as long as they can be without smaller modules in the code
    private static func random(_ length: Int) -> String { String((0..<length).map { _ in "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789".randomElement()! }) }

    var body: some View {
        Image(nsImage: image)
            .interpolation(.none).resizable().scaledToFit()
            .frame(minWidth: 170, maxWidth: 280, minHeight: 170, maxHeight: 280) // large: a poor camera is not sharp up close
            .opacity(phones.busy ? 0.3 : 1)
            .padding(28) // with the border of the image, the 4 modules of white which the standard asks
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("QR code to pair the phone")
            .onChange(of: phones.candidates) { checkScanned() }
            .task {
                while !Task.isCancelled {
                    phones.askForPairing()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            .onChange(of: phones.busy) { _, busy in
                guard !busy else { return }
                // A code which did not work, or was stopped, is not valid anymore
                if scanned, phones.notice?.level != .success {
                    (name, password, scanned) = (Self.newName(), Self.newPassword(), false)
                } else {
                    checkScanned() // the phone may have scanned it meanwhile
                }
            }
    }

    /// The phone which has scanned the code announces itself with the name written in it
    private func checkScanned() {
        guard !scanned, !phones.busy, let endpoint = phones.candidates.first(where: { $0.service == name }) else { return }
        scanned = true
        phones.pair(endpoint, code: password)
    }

    private var image: NSImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data("WIFI:T:ADB;S:\(name);P:\(password);;".utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return NSImage() }
        return NSImage(cgImage: image, size: .zero)
    }
}

/// For a phone already known: the QR code or, as soon as the phone shows its 6 digits, where to write them
struct PairAgain: View {
    let phoneID: String
    @ObservedObject private var phones = Phones.shared
    @State private var code = ""
    @State private var tried = false
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 14) {
            if let page = WirelessEndpoint.codePage(of: phoneID, in: phones.candidates) {
                TextField("Pairing code", text: $code, prompt: Text("000000"))
                    .labelsHidden().textFieldStyle(.plain).multilineTextAlignment(.center)
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .frame(width: 190).padding(.vertical, 12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    .disabled(phones.busy)
                    .focused($writing)
                    .onAppear { (code, tried, writing) = ("", false, true) }
                    .onChange(of: code) { _, value in
                        code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
                        guard code.count == 6, !phones.busy else { return }
                        tried = true
                        phones.pair(page, code: code)
                    }
                    .onChange(of: phones.busy) { _, busy in if !busy { (code, writing) = ("", true) } }
            } else {
                PairingCode()
            }
            if tried, let notice = phones.notice, notice.level == .error {
                Text(notice.detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
            }
        }
        .tint(Theme.accent)
    }
}
