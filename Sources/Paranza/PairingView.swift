// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import CoreImage
import SwiftUI

/// The sheet to add a phone: everything in one place, and the phone decides the way by what it shows
struct PairingView: View {
    @ObservedObject private var phones = Phones.shared
    @State private var byAddress = false
    @State private var address = ""
    @State private var code = ""

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                Text("Add a Phone").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                HStack(spacing: 28) {
                    PairingPane().frame(width: 300, height: 300)
                    steps
                }
                DisclosureGroup("The phone cannot scan, or is not found", isExpanded: $byAddress) { addressFields.padding(.top, 10) }
                    .disabled(phones.busy)
            }
            .padding(24)
            Divider()
            footer.padding(.horizontal, 24).padding(.vertical, 12)
        }
        .frame(width: 680)
        .fixedSize(horizontal: false, vertical: true) // or the sheet cuts the address, when it opens
        .tint(Theme.accent)
        .onAppear { if phones.pairedHost == nil { phones.clearNotice() } }
        .onChange(of: phones.pairedHost, initial: true) { _, host in
            if let host { (byAddress, address, code) = (true, "\(host):", "") }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 16) {
            IconRow(icon: "1.circle.fill", title: "Open Wireless debugging on the phone",
                detail: "It is in Settings › Developer options. Turn it on, and touch its name.")
            IconRow(icon: "2.circle.fill", title: "Touch “Pair device with QR code”",
                detail: "Scan the code which you see here. Paranza does the rest.")
            IconRow(icon: "questionmark.circle", title: "No Developer options?",
                detail: "In About phone, touch the build number 7 times. On a Xiaomi, the OS version.", color: .secondary)
        }
    }

    private var addressFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose “Pair device with pairing code” on the phone. If its 6 digits are not asked here, write all of it:")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Address and port", text: $address, prompt: Text("192.168.1.8:37531"))
                TextField("Pairing code", text: $code, prompt: Text("6 digits")).frame(width: 90)
                    .onChange(of: code) { code = WirelessEndpoint.code(code) }
                Button("Connect", action: connect).disabled(written == nil || ![0, 6].contains(code.count))
            }
            .monospacedDigit().onSubmit(connect)
            Text("A phone already paired needs no code: its address is at the top of Wireless debugging.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var written: WirelessEndpoint? { .parse(address, kind: code.isEmpty ? .connect : .pairing) }

    private func connect() {
        guard let written else { return }
        if code.isEmpty { phones.connect(written) } else if code.count == 6 { phones.pair(written, code: code) }
        code = "" // it is valid only once
    }

    private var footer: some View {
        HStack {
            NoticeRow(notice: phones.notice ?? hint)
            Spacer()
            if phones.denied, !phones.busy {
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                }
            }
            Button(phones.busy ? "Stop" : "Close") { if phones.busy { phones.cancel() } else { phones.pairing = false } }
                .keyboardShortcut(.cancelAction)
        }
        .frame(minHeight: 36)
    }

    private var hint: Phones.Notice {
        if phones.denied { return .init(.warning, "Paranza cannot look for phones", "Allow it in Privacy & Security › Local Network.") }
        if phones.devices.contains(where: { $0.state == .unauthorized }) {
            return .init(.warning, "The phone is asking for your permission", "Unlock it, and allow debugging from this Mac.")
        }
        return .init(.info, "Waiting for the phone", "It must be on the same Wi-Fi as this Mac. It is paired only once.")
    }
}

/// A QR code which pairs the phone that scans it: in the sheet, in the home, and in the window of a phone which
/// does not know this Mac anymore
struct PairingCode: View {
    /// Valid for one phone, once
    private struct Invitation {
        let name = "Paranza-" + random(4)
        let password = random(10)
        var used = false

        /// Together as long as they can be without smaller modules in the code
        private static func random(_ length: Int) -> String {
            String((0..<length).map { _ in "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789".randomElement()! })
        }

        /// What Android looks for: the phone then announces itself with this name, and asks for this password
        var image: NSImage {
            let text = Data("WIFI:T:ADB;S:\(name);P:\(password);;".utf8)
            let code = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": text, "inputCorrectionLevel": "M"])?.outputImage
            guard let code, let image = NSBitmapImageRep(ciImage: code).cgImage else { return NSImage() }
            return NSImage(cgImage: image, size: code.extent.size)
        }
    }

    @ObservedObject private var phones = Phones.shared
    @State private var invitation = Invitation()

    var body: some View {
        Image(nsImage: invitation.image)
            .interpolation(.none).resizable().scaledToFit()
            .frame(minWidth: 170, maxWidth: 280, minHeight: 170, maxHeight: 280) // large: a poor camera is not sharp up close
            .opacity(phones.busy ? 0.3 : 1)
            .padding(28) // with the border of the image, the 4 modules of white which the standard asks
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("QR code to pair the phone")
            .onChange(of: phones.candidates) { welcome() }
            .onChange(of: phones.busy) { welcome() }
            .task {
                while !Task.isCancelled {
                    phones.askForPairing()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
    }

    private func welcome() {
        if phones.busy { return }
        if invitation.used { invitation = Invitation() } // it did not work, or this view would not be here anymore
        guard let guest = phones.candidates.first(where: { $0.service == invitation.name }) else { return }
        invitation.used = true
        phones.pair(guest, code: invitation.password)
    }
}

/// The QR code or, as soon as a phone shows its 6 digits, where to write them. With phoneID, only for that phone.
struct PairingPane: View {
    var phoneID: String?
    @ObservedObject private var phones = Phones.shared
    @State private var tried = false

    var body: some View {
        let pages = WirelessEndpoint.codePages(of: phoneID, in: phones.candidates)
        VStack(spacing: 14) {
            if pages.isEmpty { PairingCode() }
            ForEach(pages) { page in
                if phoneID == nil { Text("Write the 6 digits of the phone").font(.headline) }
                if pages.count > 1 { Text(page.address).monospacedDigit().foregroundStyle(.secondary) }
                CodeField(page: page, tried: $tried)
            }
            // In the sheet it is at the bottom
            if phoneID != nil, tried, let notice = phones.notice, notice.level == .error {
                Text(notice.detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
            }
        }
        .tint(Theme.accent)
    }
}

/// Pairs by itself at the last digit
private struct CodeField: View {
    let page: WirelessEndpoint
    @Binding var tried: Bool
    @ObservedObject private var phones = Phones.shared
    @State private var code = ""
    @FocusState private var writing: Bool

    var body: some View {
        TextField("Pairing code", text: $code, prompt: Text("000000"))
            .labelsHidden().textFieldStyle(.plain).multilineTextAlignment(.center)
            .font(.system(size: 40, weight: .semibold, design: .monospaced))
            .frame(width: 190).padding(.vertical, 12)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .disabled(phones.busy)
            .focused($writing)
            .onAppear { (tried, writing) = (false, true) }
            .onChange(of: code) {
                code = WirelessEndpoint.code(code)
                guard code.count == 6, !phones.busy else { return }
                tried = true
                phones.pair(page, code: code)
            }
            .onChange(of: phones.busy) { _, busy in if !busy { (code, writing) = ("", true) } }
    }
}
