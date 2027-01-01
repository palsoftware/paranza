// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// The phones around this Mac: finds them, pairs them, connects them again, and sends them files
@MainActor
final class Phones: ObservableObject {
    static let shared = Phones()

    struct Notice: Equatable {
        enum Level { case info, working, success, warning, error }
        let level: Level
        let title: String
        let detail: String
        var asksOnPhone = false // the phone may ask to confirm
        init(_ level: Level, _ title: String, _ detail: String) { (self.level, self.title, self.detail) = (level, title, detail) }

        var pose: MascotLayer.Pose {
            switch level {
            case .info: .ready
            case .working: asksOnPhone ? .pointing : .carrying
            case .success: .cheering
            case .warning, .error: .fainted
            }
        }
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var endpoints: [WirelessEndpoint] = []
    @Published private(set) var problem: String? // of adb
    @Published private(set) var denied = false // macOS keeps Paranza out of the local network
    @Published private(set) var busy = false // pairing, or connecting
    @Published private(set) var pairedHost: String? // paired, but its port is unknown: the user has to write it
    @Published private(set) var refused = Set<String>() // these phones do not know this Mac anymore: to pair again
    @Published var notice: Notice? { didSet { if let notice, notice != oldValue { DebugLog.shared.add("\(notice.title) \(notice.detail)") } } }
    @Published var transfer: Notice?
    @Published var companion: Notice? // it came or went, for a few seconds
    @Published var pairing = false { didSet { schedule() } } // the sheet
    @Published var opened: String? // the phoneID of the phone in the window
    @Published var chosen: String? // in the home, when there are several
    @Published var dropping: NSWindow? // where the user is about to drop files

    /// Show a phone in its window
    var open: @MainActor (Device) -> Void = { _ in }
    /// The phone opens by itself only once, or it would come back after the user has closed it
    var mayOpenAlone = true

    static let reconnectsKey = "wirelessReconnect", opensAloneKey = "openPhoneAlone"
    private let defaults = UserDefaults.standard
    private var reconnects: Bool { defaults.object(forKey: Self.reconnectsKey) as? Bool ?? true }
    private var opensAlone: Bool { defaults.object(forKey: Self.opensAloneKey) as? Bool ?? true }

    private let browser = WirelessBrowser()
    private var all: [Device] = [] // devices has each phone only once for each link
    private var action: Task<Void, Never>?
    private var rejoining: (endpoints: [WirelessEndpoint], task: Task<Void, Never>)? { didSet { oldValue?.task.cancel() } }
    private var target: WirelessEndpoint?
    @Published private var suspended = Set<String>() // disconnected by the user
    @Published private var waking: [String: Task<Void, Never>] = [:] // by phoneID

    var online: [Device] { devices.filter { $0.state == .online } }
    var current: Device? { online.first { $0.id == chosen } ?? online.first }
    var connections: [WirelessEndpoint] { endpoints.filter { $0.kind == .connect } }
    var candidates: [WirelessEndpoint] { endpoints.filter { $0.kind == .pairing } }

    // MARK: The state of each phone

    /// Everything Paranza knows about a phone goes through here: see PhoneState
    func state(_ phoneID: String) -> PhoneState { .of(facts(phoneID)) }

    func facts(_ phoneID: String) -> PhoneState.Facts {
        let endpoint = endpoint(phoneID)
        let blocked = "macOS does not let Paranza look for phones. Allow it in Privacy & Security › Local Network."
        return .init(
            online: online.contains { $0.phoneID == phoneID },
            unauthorized: devices.contains { device in
                device.state == .unauthorized && (device.phoneID == phoneID || endpoint?.matches(device) == true)
            },
            problem: problem ?? (denied ? blocked : nil),
            known: known.contains { WirelessEndpoint.phoneID($0) == phoneID },
            wanted: misses(phoneID),
            trying: busy && target.map { WirelessEndpoint.phoneID($0.phone) == phoneID } == true,
            refused: refused.contains { WirelessEndpoint.phoneID($0) == phoneID },
            announced: endpoint != nil,
            waking: waking[phoneID] != nil,
            companion: CompanionLink.shared.states[phoneID])
    }

    /// The phones to show beside the connected ones: already paired, and of which something is known
    var around: [String] {
        Set(known.compactMap(WirelessEndpoint.phoneID)).sorted().filter { ![.connected, .away].contains(state($0)) }
    }

    /// Also the ones which are away, or only on the cable
    var everyPhone: [String] { Set(known.compactMap(WirelessEndpoint.phoneID) + devices.filter { $0.state == .online }.map(\.phoneID)).sorted() }

    private func endpoint(_ phoneID: String) -> WirelessEndpoint? {
        connections.first { WirelessEndpoint.phoneID($0.phone) == phoneID }
    }

    func name(phoneID: String) -> String {
        names.first { WirelessEndpoint.phoneID($0.key) == phoneID }?.value ?? online.first { $0.phoneID == phoneID }?.name ?? "Paired phone"
    }

    func connect(phoneID: String) { if let endpoint = endpoint(phoneID) { connect(endpoint) } else { turnOn(phoneID) } }

    /// Also when the user had turned it off: now the user wants it on
    func turnOn(_ phoneID: String) {
        suspended = suspended.filter { WirelessEndpoint.phoneID($0) != phoneID }
        CompanionLink.shared.turnOn(phoneID)
    }

    /// The companion tries for about a minute, off and on: see Debugging.java
    func isWaking(_ phoneID: String) {
        waking[phoneID]?.cancel()
        waking[phoneID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(70))
            if !Task.isCancelled { self?.waking[phoneID] = nil }
        }
    }

    /// Connected through this endpoint, or in another way over the Wi-Fi
    func device(_ endpoint: WirelessEndpoint) -> Device? {
        let links = all.filter { $0.state == .online && endpoint.matches($0) }.map(\.phoneID)
        return online.first { $0.wireless && links.contains($0.phoneID) }
    }

    func address(_ device: Device) -> String { connections.first { $0.matches(device) }?.address ?? device.id }

    // MARK: Finding

    func start() {
        browser.changed = { [weak self] in self?.update(endpoints: $0) }
        browser.denied = { [weak self] in self?.denied = $0 }
        Device.watch { devices, problem in
            MainActor.assumeIsolated { Phones.shared.update(devices, problem) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Phones.shared.refresh() }
        }
        refresh()
    }

    func refresh() {
        guard !busy else { return }
        (notice, pairedHost) = (nil, nil)
        update(endpoints: [])
        browser.restart()
    }

    /// The user may have just allowed the local network: then all starts again
    func askForPairing() { if denied { browser.restart() } else { browser.askForPairing() } }

    private func update(endpoints: [WirelessEndpoint]) {
        guard endpoints != self.endpoints else { return }
        let pages = Set(candidates.map(\.id))
        self.endpoints = endpoints
        for page in candidates where !pages.contains(page.id) { DebugLog.shared.add("🟡 The phone is ready to pair: \(page.address)") }
        rememberServices()
        schedule()
    }

    private func update(_ list: [Device], _ problem: String?) {
        let before = online
        (all, self.problem) = (list, problem)
        // adb may reach the same phone by address and by name. To change the one in use would open its window again.
        let links = Dictionary(grouping: list.filter { $0.state == .online && $0.wireless }, by: \.phoneID)
        let kept = links.mapValues { same in (same.first { device in before.contains { $0.id == device.id } } ?? same[0]).id }
        devices = list.filter { $0.state != .online || !$0.wireless || kept[$0.phoneID] == $0.id }
        for phoneID in links.keys {
            CompanionLink.shared.reached(phoneID)
            waking.removeValue(forKey: phoneID)?.cancel()
        }
        rememberServices()
        // Not at each change of the list: with another phone connected, an error would vanish before anybody reads it
        let arrived = online.contains { device in !before.contains { $0.phoneID == device.phoneID } }
        if !busy, arrived, before.isEmpty || notice?.level == .error { (notice, pairedHost) = (nil, nil) }
        schedule()
        if opensAlone, mayOpenAlone, opened == nil, !busy {
            let last = defaults.string(forKey: "lastPhone")
            if let device = online.first(where: { $0.phoneID == last }) ?? online.first { open(device) }
        }
        // The companion may wait at the last step of its guide. For the phone in the window, AppDelegate does it.
        for device in online where device.phoneID != opened && !before.contains(where: { $0.phoneID == device.phoneID }) {
            Task {
                let state = await Task.detached { Companion.state(serial: device.id) }.value
                if state == .unlinked, opened != device.phoneID { linkCompanion(device) }
            }
        }
    }

    // MARK: Connecting again

    /// Only the phones which adb has really accepted. By name, never by address: the router may have
    /// given it to another one.
    private var known: Set<String> {
        get { Set(defaults.stringArray(forKey: "wirelessPhones") ?? []) }
        set { if newValue != known { defaults.set(newValue.sorted(), forKey: "wirelessPhones") } }
    }
    func isKnown(_ endpoint: WirelessEndpoint) -> Bool { known.contains(endpoint.phone) }

    /// On the network a phone has only a code: its name is the one of the last time it was connected
    func name(_ endpoint: WirelessEndpoint) -> String {
        names[endpoint.phone] ?? (isKnown(endpoint) ? "Paired phone" : endpoint.service)
    }
    private var names: [String: String] {
        get { defaults.dictionary(forKey: "wirelessNames") as? [String: String] ?? [:] }
        set { if newValue != names { defaults.set(newValue, forKey: "wirelessNames") } }
    }

    private func rememberServices() {
        for endpoint in connections {
            guard let device = all.first(where: { $0.state == .online && endpoint.matches($0) }) else { continue }
            known.insert(endpoint.phone)
            names[endpoint.phone] = device.name
            pairedAgain(endpoint.phone)
        }
    }

    private func pairedAgain(_ phone: String) {
        if refused.contains(phone) { // it was suspended only for this
            refused.remove(phone)
            suspended.remove(phone)
        }
    }

    /// The phones to connect by themselves: one is enough, and none while the user is adding a phone, because
    /// each attempt would clear the code which they are writing
    nonisolated static func missing(
        in endpoints: [WirelessEndpoint], sheet: Bool, known: Set<String>, suspended: Set<String>, devices: [Device]
    ) -> [WirelessEndpoint] {
        if sheet || devices.contains(where: { $0.state == .online }) { return [] }
        let asking = devices.filter { $0.state == .unauthorized }
        return WirelessEndpoint.newestFirst(endpoints.filter { endpoint in
            known.subtracting(suspended).contains(endpoint.phone) && !asking.contains(where: endpoint.matches)
        })
    }

    /// Seconds before each round: quick at the beginning, then once a minute
    nonisolated static func pause(before round: Int) -> Int { min(1 << min(round, 6), 60) }

    /// Connects the missing phones, all of them at each round. It starts again when they change, and when the setting does.
    func schedule() {
        let missing = reconnects
            ? Self.missing(in: connections, sheet: pairing, known: known, suspended: suspended, devices: devices) : []
        guard missing != rejoining?.endpoints ?? [] else { return }
        rejoining = missing.isEmpty ? nil : (missing, Task { [weak self] in
            for round in 0... {
                try? await Task.sleep(for: .seconds(Self.pause(before: round)))
                for endpoint in missing {
                    guard !Task.isCancelled, let self else { return }
                    self.connect(endpoint, alone: true)
                    await self.action?.value
                }
            }
        })
    }

    /// Over the Wi-Fi, now
    func reaches(_ phoneID: String) -> Bool { online.contains { $0.phoneID == phoneID && $0.wireless } }

    /// Paranza would connect this phone again, if only its Wireless debugging were on
    func misses(_ phoneID: String) -> Bool {
        reconnects && Self.misses(phoneID, known: known, suspended: suspended, online: online)
    }

    nonisolated static func misses(_ phoneID: String, known: Set<String>, suspended: Set<String>, online: [Device]) -> Bool {
        func same(_ id: String) -> Bool { WirelessEndpoint.phoneID(id) == phoneID }
        return known.contains(where: same) && !suspended.contains(where: same) && !online.contains { $0.phoneID == phoneID }
    }

    /// Until the user connects it again
    func disconnect(_ device: Device) {
        let same = all.filter { $0.wireless && $0.phoneID == device.phoneID }
        suspended.formUnion(connections.filter { endpoint in same.contains(where: endpoint.matches) }.map(\.phone))
        rejoining = nil
        DispatchQueue.global().async { for device in same { _ = try? Adb.run("disconnect", device.id) } }
        notice = Notice(.info, "\(device.name) is disconnected", "It stays so until you connect it again.")
    }

    // MARK: Pairing and connecting

    func clearNotice() { if !busy { (notice, pairedHost) = (nil, nil) } }

    func cancel() {
        if let target { suspended.insert(target.phone) }
        action?.cancel()
        mayOpenAlone = false // adb goes on, and may still connect
        (action, target, busy) = (nil, nil, false)
        notice = Notice(.info, "Stopped", "Try again when you want.")
    }

    /// What the user has to know. Nothing, when the window of the phone already says it.
    private struct Failure: Error { var notice: Notice? }

    func pair(_ page: WirelessEndpoint, code: String) {
        run(page, "Pairing…") {
            let endpoint = try await self.introduce(page, code)
            do { return try await self.join(endpoint) } catch {
                if !Task.isCancelled { self.pairedHost = page.host }
                throw error
            }
        }
    }

    func connect(_ endpoint: WirelessEndpoint, alone: Bool = false) {
        // The user may have written the address of a phone already found
        let endpoint = connections.first { $0.address == endpoint.address } ?? endpoint
        run(endpoint, "Connecting…", alone: alone) { try await self.join(endpoint) }
    }

    /// One at a time, until the phone is there, something fails, or the user stops it
    private func run(_ endpoint: WirelessEndpoint, _ title: String, alone: Bool = false, _ work: @escaping () async throws -> Device) {
        guard !busy else { return }
        if !alone {
            rejoining = nil
            suspended.remove(endpoint.phone)
        }
        (busy, pairedHost, target) = (true, nil, endpoint)
        notice = Notice(.working, title, endpoint.address)
        action = Task {
            var device: Device?, failure: Notice?
            do { device = try await work() } catch {
                failure = (error as? Failure)?.notice
                device = target.flatMap(self.device) // it may have come meanwhile
            }
            if Task.isCancelled { return }
            (busy, action, target) = (false, nil, nil)
            if let device {
                notice = Notice(.success, "\(device.name) is connected", address(device))
                pairing = false
                if opensAlone, opened == nil, !alone || mayOpenAlone { open(device) }
            } else {
                notice = failure
            }
            schedule()
        }
    }

    /// Gives the code to the phone, and finds where to connect it: its port for pairing is another one, and lasts a moment
    private func introduce(_ page: WirelessEndpoint, _ code: String) async throws -> WirelessEndpoint {
        // The code is an input: the arguments are visible to every other app
        let text = try await adb(["pair", page.address], input: code, failure: "Could not pair")
        guard text.contains("Successfully paired") else {
            throw Failure(notice: Notice(.error, "Could not pair", Self.reason(text, pairing: true)))
        }
        notice = Notice(.working, "Paired. Looking for the phone…", "Keep Wireless debugging on.")
        let guid = Self.guid(text)
        // adb may connect it by itself, and before Paranza finds it
        let named = guid.map { WirelessEndpoint(kind: .connect, service: $0, host: page.host, port: page.port) }
        if let named {
            known.insert(named.phone)
            pairedAgain(named.phone)
            if let phoneID = WirelessEndpoint.phoneID(named.phone) { expected[phoneID] = .now + 600 }
        }
        let found = try await wait(8) {
            WirelessEndpoint.connection(afterPairing: page.host, guid: guid, in: self.connections)
                ?? named.flatMap { self.device($0) == nil ? nil : $0 }
        }
        if let found { return found }
        pairedHost = page.host
        throw Failure(notice: Notice(.warning, "Paired, but not connected",
            "Write the port shown at the top of the Wireless debugging page. The code is not needed anymore."))
    }

    private func join(_ endpoint: WirelessEndpoint) async throws -> Device {
        target = endpoint
        if let device = device(endpoint) { return device }
        notice = Notice(.working, "Connecting…", endpoint.address)
        func connect() async throws -> String { try await adb(["connect", endpoint.address], failure: "Could not connect") }
        var text = try await connect()
        if Self.isRefusal(text) { // the Wi-Fi may have dropped in the middle
            try await Task.sleep(for: .seconds(1))
            text = try await connect()
        }
        if Self.isRefusal(text), isKnown(endpoint), device(endpoint) == nil {
            refused.insert(endpoint.phone)
            suspended.insert(endpoint.phone)
            if let phoneID = WirelessEndpoint.phoneID(endpoint.phone) { CompanionLink.shared.askToPair(phoneID) }
            if !pairing { throw Failure() } // the QR code is already there, and says it all
        }
        // adb says "failed" with a success code too, and "connected" before the phone is there
        var reason = Self.reason(text, pairing: false)
        if text.contains("connected to ") {
            func refuses() -> Bool { devices.contains { $0.state == .unauthorized && endpoint.matches($0) } }
            if let device = try await wait(5, unless: refuses, { self.device(endpoint) }) { return device }
            reason = refuses() ? "The phone does not trust this Mac. Unlock it and allow debugging, or pair it again."
                : Self.reason("timeout", pairing: false)
        }
        throw Failure(notice: Notice(.error, "Could not connect", reason))
    }

    private func adb(_ arguments: [String], input: String? = nil, failure: String) async throws -> String {
        do {
            let text = try await Self.ask(arguments, input: input).text
            DebugLog.shared.add("adb \(arguments[0]): \(text)")
            try Task.checkCancellation()
            return text
        } catch { throw Failure(notice: Notice(.error, failure, error.localizedDescription)) }
    }

    private func wait<T>(_ seconds: Double, unless stop: () -> Bool = { false }, _ find: () -> T?) async throws -> T? {
        let end = ContinuousClock.now + .seconds(seconds)
        while true {
            if let found = find() { return found }
            if stop() || .now > end { return nil }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    nonisolated static func guid(_ answer: String) -> String? {
        answer.firstMatch(of: #/guid=([^\s\]]+)/#).map { String($0.1) }
    }

    /// The phone answered, but does not trust the certificate of this Mac. adb gives no reason only then:
    /// "failed to connect to 192.168.1.2:43021", and not "failed to connect to '192.168.1.2:43021': Connection refused".
    nonisolated static func isRefusal(_ text: String) -> Bool {
        text.contains("failed to connect to ") && !text.contains("': ")
    }

    /// The answer of adb, for who does not know adb
    nonisolated static func reason(_ text: String, pairing: Bool) -> String {
        if !pairing, isRefusal(text) { return "The phone does not know this Mac. Pair it first." }
        let port = pairing ? "under the 6 digits" : "at the top of the Wireless debugging page"
        let reasons = [
            (#/wrong password|invalid pairing/#, "These are not the digits on the phone now. Open the code again."),
            (#/connection refused/#, "Nobody answers at that port. The right one is \(port), and changes each time."),
            (#/no route|unreachable|not permitted/#, "This Mac cannot reach the phone. Is a VPN on? Is Paranza allowed in Privacy & Security › Local Network?"),
            (#/timed out|timeout|^\s*$/#, "The phone is silent. Is it on, and on the same Wi-Fi as this Mac? Its port is \(port)."),
            (#/authenticate|not authorized/#, "The phone does not know this Mac. Pair it first."),
        ]
        if let (_, reason) = reasons.first(where: { text.lowercased().contains($0.0) }) { return reason }
        return pairing ? "Leave the 6 digits open on the phone, and write them again." : String(text.suffix(180))
    }

    // MARK: Files

    private var queue: [(file: URL, phoneID: String)] = []
    private var total = 0, installed = 0, sending = false, failures: [String] = []
    /// For the files of the other apps, and for the folders to change. Emptied when all is sent.
    private let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("Paranza-\(UUID().uuidString)")
    private var arrived: [String: [Arrival.Item]] = [:] // by phoneID, to tell them all at once
    private var awaited = 0 // files which another app has yet to write

    var isSending: Bool { transfer?.level == .working }

    /// Apps are installed, the rest goes to a folder in the downloads of the phone. More files can be added meanwhile.
    func send(_ files: [URL], to device: Device) {
        guard !files.isEmpty else { return }
        queue += files.map { ($0, device.phoneID) }
        total += files.count
        guard !sending else { return }
        sending = true
        Task { await sendAll() }
    }

    /// By phoneID, until when a new companion is no surprise: the user has just paired the phone, or installed it
    private var expected: [String: Date] = [:]
    func expectsCompanion(_ phoneID: String) -> Bool { expected[phoneID].map { $0 > .now } ?? false }

    private var unlinkable = Set<String>() // by phoneID: they refused, and the user knows it

    /// The companion is already on the phone: only its permission is missing
    func linkCompanion(_ device: Device) {
        Task {
            do {
                let result = try await Self.ask(Companion.allow(serial: device.id))
                guard result.done else { throw PhoneError(Self.reason(notSent: result.text)) }
                unlinkable.remove(device.phoneID)
                CompanionLink.shared.pair(device.phoneID, serial: device.id)
            } catch {
                guard unlinkable.insert(device.phoneID).inserted else { return } // not at every connection
                transfer = Notice(.error, "Paranza Companion is not connected", error.localizedDescription)
            }
        }
    }

    /// Photos and Mail write their files only once they are dropped
    func send(_ promises: [NSFilePromiseReceiver], to device: Device) {
        let folder = temporary.appendingPathComponent(UUID().uuidString)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            transfer = Notice(.error, "Not everything arrived", error.localizedDescription)
            return
        }
        for promise in promises {
            awaited += 1
            var counted = false
            if !isSending { transfer = Notice(.working, "Getting the files…", "") }
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { file, error in
                MainActor.assumeIsolated {
                    let phones = Phones.shared
                    // One promise may bring several files, and it tells how many only now
                    if !counted { phones.awaited += max(promise.fileNames.count, 1) - 1 }
                    counted = true
                    phones.awaited = max(phones.awaited - 1, 0)
                    if let error {
                        phones.failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
                        if !phones.sending { phones.finishSending() }
                    } else {
                        phones.send([file], to: device)
                    }
                }
            }
        }
    }

    private func sendAll() async {
        var sent = 0
        while !queue.isEmpty {
            let (file, phoneID) = queue.removeFirst()
            sent += 1
            do { try await send(file, to: phoneID, count: "\(sent) of \(total)") } catch {
                failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
            if queue.isEmpty { await tellArrived() } // more files may come meanwhile
        }
        finishSending()
    }

    private func tellArrived() async {
        let all = arrived
        arrived = [:]
        for (phoneID, items) in all {
            guard let device = online.first(where: { $0.phoneID == phoneID })?.id else { continue }
            let picture = await Arrival.picture(of: items)
            DispatchQueue.global().async { try? Arrival.tell(items, picture: picture, device: device) }
        }
    }

    private func finishSending() {
        if failures.isEmpty {
            transfer = Notice(.success, Self.done(files: total - installed, apps: installed), "")
        } else {
            let more = failures.count > 1 ? " And \(failures.count - 1) more." : ""
            transfer = Notice(.error, "Not everything arrived", failures[0] + more)
        }
        (total, installed, sending, failures) = (0, 0, false, [])
        if awaited == 0 { try? FileManager.default.removeItem(at: temporary) }
    }

    private func send(_ file: URL, to phoneID: String, count: String) async throws {
        let app = file.pathExtension.lowercased() == "apk"
        let name = file == Companion.file ? "Paranza Companion" : file.lastPathComponent
        var notice = Notice(.working, (app ? "Installing " : "Sending ") + name + "…",
            app ? (total > 1 ? count + ". " : "") + "If the phone asks, confirm there." : count)
        notice.asksOnPhone = app
        var reason = ""
        for attempt in 0..<2 { // again if the connection was lost: over Wi-Fi it happens
            transfer = notice
            guard let device = await waitFor(phoneID) else { throw PhoneError("The phone is not connected anymore.") }
            if await CompanionLink.shared.isReal(phoneID, serial: device.id) == false {
                throw PhoneError("This may not be your phone: something else on this Wi-Fi may be answering in its place.")
            }
            let phone = ["-s", device.id]
            var result: (done: Bool, text: String)
            if app {
                _ = try? await Self.ask(phone + ["shell", "input keyevent WAKEUP"]) // or nobody sees what it asks
                result = try await Self.ask(phone + ["install", "-r", file.path], timeout: nil)
                if result.done, file == Companion.file {
                    result = try await Self.ask(Companion.allow(serial: device.id))
                    expected[phoneID] = .now + 60
                    if result.done { CompanionLink.shared.pair(phoneID, serial: device.id) }
                }
                if result.done {
                    installed += 1
                    await Task.detached { try? Arrival.tellInstalled(device: device.id) }.value // before the next one
                }
            } else {
                let temporary = temporary
                var isFolder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) else { throw PhoneError("It is not there anymore.") }
                let folder = isFolder.boolValue
                let source = folder ? try await Task.detached { try PhoneFile.acceptable(file, copyIn: temporary) }.value : file
                // Never over a file of the phone: like the Finder, add a number
                let list = try await Self.ask(phone + ["shell", "mkdir -p \(PhoneFile.folder) && ls -1a \(PhoneFile.folder)"])
                let taken = Set(list.text.split(separator: "\n").map { $0.lowercased() })
                if list.done {
                    let name = PhoneFile.name(file.lastPathComponent, taken: taken)
                    let path = PhoneFile.folder + name
                    result = try await Self.ask(phone + ["push", source.path, path], timeout: nil)
                    if result.done, folder { _ = try? await Self.ask(phone + ["shell", "mkdir -p " + PhoneFile.quoted(path)]) } // adb skips an empty one
                    if result.done { arrived[phoneID, default: []].append(Arrival.Item(name: name, source: file, isFolder: folder)) }
                    // It was not there before: what is there now is only a part of it
                    if !result.done, let device = await waitFor(phoneID) {
                        _ = try? await Self.ask(["-s", device.id, "shell", "rm -rf " + PhoneFile.quoted(path)])
                    }
                } else {
                    result = list
                }
            }
            if result.done { return }
            reason = result.text
            if attempt == 1 || !Self.isLost(reason) { break }
        }
        throw PhoneError(Self.reason(notSent: reason))
    }

    /// Wi-Fi may need some seconds to come back
    private func waitFor(_ phoneID: String) async -> Device? {
        try? await wait(20) { self.online.first { $0.phoneID == phoneID } }
    }

    /// The connection dropped while sending, and not a refusal of the phone: to try again
    nonisolated static func isLost(_ reason: String) -> Bool {
        ["eof", "closed", "offline", "reset", "broken pipe", "no devices", "' not found"].contains(where: reason.lowercased().contains)
    }

    nonisolated static func done(files: Int, apps: Int) -> String {
        let installed = apps == 1 ? "The app is installed" : "\(apps) apps are installed"
        let sent = files == 1 ? "The file is on the phone" : "\(files) files are on the phone"
        if files == 0 { return installed }
        return apps == 0 ? sent : "\(sent), \(installed.prefix(1).lowercased() + installed.dropFirst())"
    }

    nonisolated static func reason(notSent text: String) -> String {
        if text.contains("No space left") || text.contains("INSUFFICIENT_STORAGE") { return "The phone is full." }
        if text.contains("USER_RESTRICTED") { return "The phone did not allow it. If it asks, confirm there within a few seconds. On a Xiaomi, turn on Install via USB in the developer options." }
        if text.contains("SecurityException") { return "The phone did not allow it. On a Xiaomi, turn on USB debugging (Security settings) in the developer options." }
        if text.contains("UPDATE_INCOMPATIBLE") { return "The phone has the same app from another author. Remove that one first." }
        if text.contains("PARSE_FAILED") { return "This is not an app which the phone can install." }
        if text.contains("VERSION_DOWNGRADE") { return "The phone has a newer version of this app." }
        let lines = text.split(separator: "\n") // sometimes with a long trace after the reason
        return String(lines.first { $0.contains("fail") } ?? lines.last ?? "adb gave no reason")
    }

    private nonisolated static func ask(_ arguments: [String], input: String? = nil, timeout: Double? = 20) async throws -> (done: Bool, text: String) {
        try await withCheckedThrowingContinuation { answer in
            DispatchQueue.global(qos: .userInitiated).async {
                answer.resume(with: Result { try Adb.ask(arguments, input: input, timeout: timeout) })
            }
        }
    }
}
