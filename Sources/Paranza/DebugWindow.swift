// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import SwiftUI

/// What has happened between Paranza and the phones, for the debug window. Only in memory.
@MainActor
final class DebugLog: ObservableObject {
    static let shared = DebugLog()

    @Published private(set) var events: [String] = []
    var video = "no phone in the window"
    private var states: [String: PhoneState] = [:]
    private let clock = {
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss.SSS"
        return clock
    }()

    func add(_ event: String) {
        events.append("\(clock.string(from: .now))  \(event.trimmingCharacters(in: .whitespacesAndNewlines))")
        if events.count > 500 { events.removeFirst(events.count - 500) }
    }

    /// Each change of state, and not each time something is published
    func noteStates() {
        for phoneID in Phones.shared.everyPhone {
            let state = Phones.shared.state(phoneID)
            if states.updateValue(state, forKey: phoneID) != state { add("\(Self.words(state)) (\(Phones.shared.name(phoneID: phoneID)))") }
        }
    }

    /// White for what is not known, or is no problem
    nonisolated static func line(_ good: Bool?, _ name: String, _ yes: String, _ no: String, unknown: String = "not known") -> String {
        switch good {
        case true: "🟢 \(name): \(yes)"
        case false: "🔴 \(name): \(no)"
        default: "⚪️ \(name): \(unknown)"
        }
    }

    nonisolated static func words(_ state: PhoneState) -> String {
        switch state {
        case .connected: "🟢 Connected"
        case .connecting: "🟡 Connecting"
        case .waking: "🟡 The Companion is turning Wireless debugging on"
        case .asking: "🟡 Waiting for your permission on the phone"
        case .ready: "🔴 Not connected: press Connect"
        case .debuggingOff: "🔴 Not connected: Wireless debugging is off"
        case .unpaired: "🔴 Not connected: the phone does not know this Mac anymore"
        case .blocked(let problem): "🔴 Not connected: \(problem)"
        case .away: "🔴 Not connected: the phone is not on the network"
        }
    }

    /// Each link of the chain, in the order in which it is needed
    nonisolated static func lines(_ facts: PhoneState.Facts, address: String?) -> [String] {
        let companion = facts.companion
        return [
            words(.of(facts)),
            line(companion != nil, "Companion", "connected, version \(companion?.version ?? 0)", "not connected"),
            // Off is fine: see the companion
            line(companion?.developer == true ? true : nil, "Developer options", "on", "", unknown: companion?.developer == false ? "off, and it works anyway" : "not known"),
            line(companion?.debugging ?? (facts.announced ? true : nil), "Wireless debugging", "on", "off"),
            line(facts.announced ? true : facts.online ? nil : false, "On the network", address ?? "yes", "not seen", unknown: "not seen, it may be on the cable"),
            line(facts.refused ? false : facts.known || facts.online, "Paired with this Mac", "yes", "no, pair it again"),
            line(facts.online, "Screen and control", "connected", "not connected"),
        ]
    }

    var status: String {
        let phones = Phones.shared, info = Bundle.main.infoDictionary ?? [:]
        var lines = [
            "THIS MAC",
            Self.line(phones.problem == nil, "adb", "working", phones.problem ?? ""),
            Self.line(!phones.denied, "Local network", "allowed", "denied by macOS"),
        ]
        for phoneID in phones.everyPhone {
            let address = phones.endpoints.first { WirelessEndpoint.phoneID($0.id) == phoneID }?.address
            lines += ["", phones.name(phoneID: phoneID).uppercased()] + Self.lines(phones.facts(phoneID), address: address)
        }
        lines += [
            "", "DETAILS",
            "Paranza \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?")), with Companion \(Companion.version)",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Video: \(video)",
        ]
        lines += phones.devices.map { "adb sees \($0.name): \($0.id), \($0.state)" }
        return lines.joined(separator: "\n")
    }

    /// Blocking. The newest first, like the events.
    nonisolated static func adbLog() -> String {
        let path = (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp/") + "/adb.\(getuid()).log"
        guard let file = FileHandle(forReadingAtPath: path) else { return "No file at \(path)" }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: size > 60_000 ? size - 60_000 : 0) // it grows for days
        return newestFirst(String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self))
    }

    /// Blocking
    nonisolated static func companionLog(serial: String?) -> String {
        guard let serial else { return "It needs a phone connected through adb." }
        let answer = try? Adb.ask(["-s", serial, "logcat", "-d", "-v", "time", "-s", "ParanzaCompanion"])
        return answer.map { newestFirst($0.text) } ?? "The phone does not answer."
    }

    /// To paste it where everybody can read it. Each phone keeps its own number, to tell one from the other.
    nonisolated static func redacted(_ text: String, phoneIDs: [String]) -> String {
        var text = text
        for (i, phoneID) in phoneIDs.enumerated() { text = text.replacingOccurrences(of: phoneID, with: "phone\(i + 1)") }
        text = text.replacing(#/adb-(?!phone\d)[^\s-]+-/#, with: "adb-phone-")
        text = text.replacing(#/\b(?!127\.)\d{1,3}(\.\d{1,3}){3}\b/#, with: "x.x.x.x")
        text = text.replacing(#/\b(fe80|f[cd][0-9a-f]{2}|[23][0-9a-f]{3}):[0-9a-f:]*:[0-9a-f:]*/#.ignoresCase(), with: "x:x")
        return text.replacing(#/\/Users\/[^\/\s]+/#, with: "~")
    }

    nonisolated static func newestFirst(_ text: String) -> String {
        text.split(separator: "\n").suffix(300).reversed().joined(separator: "\n")
    }
}

/// Opened only by a hidden shortcut: see MainMenu
final class DebugWindow: NSWindow {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = "Paranza Debug"
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(rootView: DebugView())
        setContentSize(NSSize(width: 720, height: 560))
        center()
        setFrameAutosaveName("Debug")
    }
}

private struct DebugView: View {
    private enum Page: String, CaseIterable { case status = "Status", events = "Events", adb = "adb Log", companion = "Companion Log" }

    @ObservedObject private var log = DebugLog.shared
    @State private var page = Page.status
    @State private var text = ""
    @State private var restarting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Page", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button("Restart adb", action: restart).disabled(restarting)
                    .help("When adb does not reach the phone anymore. It drops every phone for some seconds.")
                Button("Copy All", action: copy).help("The addresses and the serial numbers are hidden: you can share it")
            }
            .padding(12)
            Divider()
            ScrollView {
                Text(text).font(page == .status ? .title3 : .callout.monospaced()).lineSpacing(page == .status ? 5 : 0).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
        }
        .frame(minWidth: 620, minHeight: 300)
        .task(id: page) {
            text = ""
            while !Task.isCancelled {
                let new = await read(page)
                if !Task.isCancelled, new != text { text = new } // or a selection would be lost
                try? await Task.sleep(for: .seconds(page == .companion ? 5 : 1))
            }
        }
    }

    private func read(_ page: Page) async -> String {
        switch page {
        case .status: return log.status
        case .events: return log.events.reversed().joined(separator: "\n")
        case .adb: return await Task.detached { DebugLog.adbLog() }.value
        case .companion:
            let serial = Phones.shared.current?.id
            return await Task.detached { DebugLog.companionLog(serial: serial) }.value
        }
    }

    private func copy() {
        Task {
            var all: [String] = []
            for page in Page.allCases { all.append("===== \(page.rawValue) =====\n" + (await read(page))) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(DebugLog.redacted(all.joined(separator: "\n\n"), phoneIDs: Phones.shared.everyPhone), forType: .string)
        }
    }

    private func restart() {
        restarting = true
        log.add("adb restarted by the user")
        Task {
            await Task.detached { _ = try? Adb.run("kill-server") }.value // Device.watch starts it again
            restarting = false
        }
    }
}
