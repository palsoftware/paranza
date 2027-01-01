// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit
import CryptoKit
import Foundation
import Network

/// Talks with the companions over the Wi-Fi, without adb: see Link.java. After a restart of the phone,
/// Wireless debugging is off and adb cannot reach it: the companion turns it on again.
@MainActor
final class CompanionLink: ObservableObject {
    static let shared = CompanionLink()

    struct Pair: Codable, Equatable {
        let phoneID: String
        let id: String // how the phone calls itself on the network
        let certificate: String // its SHA-256: nobody else can answer in its place
        let secret: String // the phone accepts this Mac because of it

        /// The answer of Pairing.java: Result: Bundle[{certificate=…, id=…, secret=…}]
        init?(phoneID: String, answer: String) {
            func value(_ key: String, _ length: Int) -> String? {
                guard let start = answer.range(of: key + "=")?.upperBound else { return nil }
                let value = answer[start...].prefix { $0.isHexDigit }
                return value.count == length ? String(value) : nil
            }
            guard let id = value("id", 16), let certificate = value("certificate", 64), let secret = value("secret", 64) else { return nil }
            (self.phoneID, self.id, self.certificate, self.secret) = (phoneID, id, certificate, secret)
        }
    }

    struct State: Codable, Equatable {
        let version: Int
        let debugging: Bool
        let restarted: Bool // off because of a restart or of the Wi-Fi, not because of the user
        var developer: Bool? // the developer options are on. Nil from an older companion
        var proof: String? // see isReal. Nil from an older companion
    }

    private struct Store: Codable {
        var mac = UUID().uuidString
        var pairs: [Pair] = []
    }

    /// By phoneID, only the ones connected now
    @Published private(set) var states: [String: State] = [:]

    private var store = Store()
    private var browser: NWBrowser?
    private var services: [String: NWEndpoint] = [:] // by id of the phone
    private var talks: [String: Talk] = [:]
    private var retries: [String: Task<Void, Never>] = [:]
    private var opened: Set<String> = [] // the phones seen in the window: only about these the user is told
    private var told: [String: Bool] = [:] // by phoneID, whether the user knows it as connected
    private var asked: Set<String> = [] // by phoneID, whether to use a companion which may be false
    private var telling: [String: Task<Void, Never>] = [:]

    @MainActor private final class Talk {
        let connection: NWConnection
        var received = Data()
        var answered = true
        var unmuted = false // once, until adb reaches the phone
        var watch: Task<Void, Never>?
        init(_ connection: NWConnection) { self.connection = connection }
    }

    // Beside the keys of adb, which can do much more, a file only for the user is enough. In the keychain,
    // macOS would ask the password after each build made without the certificate of a developer.
    private static let file = URL.applicationSupportDirectory
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "it.palsoftware.paranza").appendingPathComponent("companions.json")

    private func save() throws {
        let folder = Self.file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(store).write(to: Self.file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
    }

    func start() {
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(Store.self, from: data) { store = saved }
        browse()
    }

    private func browse() {
        let browser = NWBrowser(for: .bonjour(type: "_paranza._tcp", domain: "local."), using: NWParameters())
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard case .failed = state, let self, self.browser === browser else { return }
                browser?.cancel()
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.browse() }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.services = [:]
                for result in results {
                    // Android adds " (2)" when the network still remembers the one before the restart
                    if case let .service(name, _, _, _) = result.endpoint { self.services[String(name.prefix(16))] = result.endpoint }
                }
                self.connectAll()
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// When adb has just reached the phone. Each time, because the app may have been removed meanwhile.
    func pair(_ phoneID: String, serial: String) {
        opened.insert(phoneID)
        tell(phoneID)
        guard states[phoneID] == nil else { return }
        let mac = store.mac
        DispatchQueue.global().async {
            // First too: when the app was open while it was installed, HyperOS starts it again only for this
            _ = try? Adb.ask(["-s", serial, "shell", Companion.startLink])
            guard let answer = try? Adb.ask(["-s", serial, "shell", Companion.pairing(mac: mac)]),
                let pair = Pair(phoneID: phoneID, answer: answer.text) else { return DispatchQueue.main.async { DebugLog.shared.add("The companion did not pair") } }
            _ = try? Adb.ask(["-s", serial, "shell", Companion.startLink])
            DispatchQueue.main.async { self.check(pair, wireless: Device(id: serial).wireless) }
        }
    }

    /// adb does not check who answers over the Wi-Fi: anybody there can take the name of the phone. The companion proves
    /// who it is, and only the real phone can tell adb the same proof. Nil when nobody can say.
    func isReal(_ phoneID: String, serial: String) async -> Bool? {
        guard Device(id: serial).wireless else { return true }
        for attempt in 0..<3 { // the companion may have started again meanwhile, with another proof
            if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
            guard states[phoneID]?.proof != nil,
                let answer = await Task.detached(operation: { Companion.proof(serial: serial) }).value,
                let proof = states[phoneID]?.proof else { return nil }
            if answer == proof { return true }
        }
        return false
    }

    /// Whether this may be a false companion, of a false phone. expected: the user has just paired this phone, or installed it.
    nonisolated static func isSafe(_ new: Pair, among pairs: [Pair], wireless: Bool, expected: Bool) -> Bool {
        let old = pairs.filter { $0.phoneID == new.phoneID || $0.id == new.id }
        if !wireless { return true }
        return old.isEmpty ? expected : old.allSatisfy { $0.phoneID == new.phoneID && $0.certificate == new.certificate }
    }

    private func check(_ pair: Pair, wireless: Bool) {
        if Self.isSafe(pair, among: store.pairs, wireless: wireless, expected: Phones.shared.expectsCompanion(pair.phoneID)) { return add(pair) }
        guard asked.insert(pair.phoneID).inserted else { return } // not at every connection
        let isNew = !store.pairs.contains { $0.phoneID == pair.phoneID }
        RunLoop.main.perform { // or the alert would stop the video
            MainActor.assumeIsolated {
                let alert = NSAlert()
                alert.messageText = "Do you want to use the Paranza Companion of \(Phones.shared.name(phoneID: pair.phoneID))?"
                alert.informativeText = (isNew ? "" : "It is not the same as before. This is normal if you have installed it again, or reset the phone.\n\n")
                    + "Answer Yes only on a Wi-Fi you trust, such as the one at home."
                alert.addButton(withTitle: "Yes")
                alert.addButton(withTitle: "No").keyEquivalent = "\u{1b}"
                if alert.runModal() == .alertFirstButtonReturn { self.add(pair) }
            }
        }
    }

    /// A link which comes back soon is not worth a word
    private func tell(_ phoneID: String) {
        guard opened.contains(phoneID) else { return }
        let connected = states[phoneID] != nil
        telling[phoneID]?.cancel()
        telling[phoneID] = Task { [weak self] in
            if !connected { try? await Task.sleep(for: .seconds(10)) }
            guard !Task.isCancelled, let self, self.told[phoneID] != connected, Phones.shared.opened == phoneID else { return }
            self.told[phoneID] = connected
            Phones.shared.companion = .init(connected ? .success : .warning, connected ? "Companion connected" : "Companion disconnected", "")
        }
    }

    /// Asks the companion to turn Wireless debugging on
    func turnOn(_ phoneID: String) {
        for pair in store.pairs where pair.phoneID == phoneID {
            guard let talk = talks[pair.id] else { continue }
            send(["ask": "debugging"], talk)
            DebugLog.shared.add("The companion is asked to turn Wireless debugging on")
            Phones.shared.isWaking(phoneID)
        }
    }

    /// The companion shows a notification which opens the settings where to pair
    func askToPair(_ phoneID: String) {
        for pair in store.pairs where pair.phoneID == phoneID { if let talk = talks[pair.id] { send(["ask": "pair"], talk) } }
    }

    /// Wireless debugging works: the companion can stop trying
    func reached(_ phoneID: String) {
        for pair in store.pairs where pair.phoneID == phoneID && states[phoneID] != nil {
            guard let talk = talks[pair.id] else { continue }
            talk.unmuted = false
            send(["ask": "reached"], talk)
        }
    }

    /// adb has just lost the phone: this link is probably dead too, and would notice it only after a minute
    func renew(_ phoneID: String) {
        for pair in store.pairs where pair.phoneID == phoneID && talks[pair.id] != nil {
            lost(pair)
            connect(pair) // at once: it may tell why adb lost the phone
        }
    }

    private func add(_ pair: Pair) {
        store.pairs.removeAll { $0.phoneID == pair.phoneID || $0.id == pair.id }
        store.pairs.append(pair)
        do { try save() } catch { DebugLog.shared.add("The companion is not remembered: \(error.localizedDescription)") }
        end(pair.id)
        connectAll()
    }

    private func connectAll() { for pair in store.pairs { connect(pair) } }

    private func connect(_ pair: Pair) {
        guard talks[pair.id] == nil, let service = services[pair.id] else { return }
        retries.removeValue(forKey: pair.id)?.cancel()
        let connection = NWConnection(to: service, using: Self.parameters(certificate: pair.certificate))
        let talk = Talk(connection)
        talks[pair.id] = talk
        connection.stateUpdateHandler = { [weak self, weak talk] state in
            MainActor.assumeIsolated {
                guard let self, let talk, self.talks[pair.id] === talk else { return }
                switch state {
                case .ready:
                    self.send(["mac": self.store.mac, "secret": pair.secret, "name": Host.current().localizedName ?? "Mac"], talk)
                    self.receive(pair, talk)
                case .failed, .cancelled: self.lost(pair)
                default: break
                }
            }
        }
        // It also gives up on a connection which never gets ready
        talk.watch = Task { [weak self, weak talk] in
            talk?.answered = false
            try? await Task.sleep(for: .seconds(8))
            while !Task.isCancelled, let self, let talk {
                guard talk.answered else { return self.lost(pair) }
                talk.answered = false
                self.send(["ask": "state"], talk)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        connection.start(queue: .main)
    }

    nonisolated static func parameters(certificate: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, answer in
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            answer(chain?.first.map { Self.hash(SecCertificateCopyData($0) as Data) } == certificate)
        }, .main)
        return NWParameters(tls: tls)
    }

    nonisolated static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    private func send(_ message: [String: String], _ talk: Talk) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        talk.connection.send(content: data + [0x0A], completion: .contentProcessed { _ in }) // an error ends the connection
    }

    private func receive(_ pair: Pair, _ talk: Talk) {
        talk.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self, weak talk] data, _, ended, error in
            MainActor.assumeIsolated {
                guard let self, let talk, self.talks[pair.id] === talk else { return }
                talk.received += data ?? Data()
                for line in Self.lines(&talk.received) {
                    guard let state = try? JSONDecoder().decode(State.self, from: line) else { continue }
                    talk.answered = true
                    let isNew = self.states[pair.phoneID] == nil // later, the network has had some seconds to tell the phone
                    if self.states[pair.phoneID] != state { self.states[pair.phoneID] = state }
                    if isNew {
                        DebugLog.shared.add("🟢 Companion \(state.version) connected")
                        self.tell(pair.phoneID)
                        if Phones.shared.reaches(pair.phoneID) { self.reached(pair.phoneID) }
                        if case .unpaired = Phones.shared.state(pair.phoneID) { self.askToPair(pair.phoneID) }
                    }
                    if !isNew, !talk.unmuted, Phones.shared.facts(pair.phoneID).isMute {
                        talk.unmuted = true
                        self.turnOn(pair.phoneID)
                    }
                    if !state.debugging, state.restarted, Phones.shared.misses(pair.phoneID) { self.turnOn(pair.phoneID) }
                }
                if ended || error != nil || talk.received.count > 4096 { self.lost(pair) } else { self.receive(pair, talk) }
            }
        }
    }

    /// Takes the whole lines, and leaves the rest
    nonisolated static func lines(_ data: inout Data) -> [Data] {
        var lines: [Data] = []
        while let end = data.firstIndex(of: 0x0A) {
            lines.append(Data(data[..<end]))
            data = Data(data[(end + 1)...])
        }
        return lines
    }

    private func end(_ id: String) {
        guard let talk = talks.removeValue(forKey: id) else { return }
        talk.watch?.cancel()
        talk.connection.cancel()
    }

    private func lost(_ pair: Pair) {
        end(pair.id)
        if states.removeValue(forKey: pair.phoneID) != nil {
            DebugLog.shared.add("🔴 Companion lost")
            tell(pair.phoneID)
        }
        retries[pair.id]?.cancel()
        retries[pair.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            // Not the old one: the phone may have been paired again
            guard !Task.isCancelled, let self, self.store.pairs.contains(pair) else { return }
            if let serial = Phones.shared.online.first(where: { $0.phoneID == pair.phoneID })?.id { // the phone may have stopped it
                DebugLog.shared.add("🟡 The companion is started again")
                await Task.detached { _ = try? Adb.ask(["-s", serial, "shell", Companion.startLink]) }.value
            }
            self.connect(pair)
        }
    }
}
