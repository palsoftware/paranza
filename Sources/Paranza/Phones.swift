// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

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

    enum Pairing: String, CaseIterable, Identifiable {
        case nearby = "Nearby", qr = "QR Code", code = "Pairing Code", manual = "IP Address"
        var id: Self { self }
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var endpoints: [WirelessEndpoint] = []
    @Published private(set) var problem: String? // of adb
    @Published private(set) var denied = false // macOS keeps Paranza out of the local network
    @Published private(set) var searching = true
    @Published private(set) var busy = false // pairing, or connecting
    @Published private(set) var pairedHost: String? // paired, but its port is unknown: the user has to write it
    @Published private(set) var refused = Set<String>() // these phones do not know this Mac anymore: to pair again
    @Published var notice: Notice? { didSet { if let notice, notice != oldValue { DebugLog.shared.add("\(notice.title) \(notice.detail)") } } }
    @Published var transfer: Notice?
    @Published var companion: Notice? // it came or went, for a few seconds
    @Published var pairing: Pairing? { didSet { schedule() } } // the sheet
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
    private var retry: (endpoint: WirelessEndpoint, task: Task<Void, Never>)? { didSet { oldValue?.task.cancel() } }
    private var target: WirelessEndpoint?
    @Published private var suspended = Set<String>() // disconnected by the user
    @Published private var waking: [String: Task<Void, Never>] = [:] // by phoneID
    private var attempts: [String: Int] = [:]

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

    func device(_ endpoint: WirelessEndpoint) -> Device? {
        guard let device = all.first(where: { $0.state == .online && endpoint.matches($0) }) else { return nil }
        return online.first { $0.phoneID == device.phoneID && $0.wireless }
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

    /// Opens the sheet: with the phones found, or with the QR code if there is none
    func addPhone() { pairing = online.isEmpty && connections.isEmpty ? .qr : .nearby }

    func refresh() {
        guard !busy else { return }
        (notice, pairedHost, attempts, searching) = (nil, nil, [:], true)
        update(endpoints: [])
        browser.restart()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.searching = false }
    }

    func askForPairing() { browser.askForPairing() }

    private func update(endpoints: [WirelessEndpoint]) {
        guard endpoints != self.endpoints else { return }
        let pages = Set(candidates.map(\.id))
        self.endpoints = endpoints
        for page in candidates where !pages.contains(page.id) { DebugLog.shared.add("🟡 The phone is ready to pair: \(page.address)") }
        attempts = attempts.filter { address, _ in endpoints.contains { $0.address == address } }
        rememberServices()
        schedule()
    }

    private func update(_ list: [Device], _ problem: String?) {
        let before = online
        (all, self.problem) = (list, problem)
        // adb may have the same phone twice, by address and by name: keep the one already chosen
        var chosen: [String: String] = [:]
        for device in list where device.state == .online && device.wireless {
            if chosen[device.phoneID] == nil || online.contains(where: { $0.id == device.id }) {
                chosen[device.phoneID] = device.id
            }
        }
        devices = list.filter { !$0.wireless || $0.state != .online || chosen[$0.phoneID] == $0.id }
        for phoneID in chosen.keys {
            CompanionLink.shared.reached(phoneID)
            waking.removeValue(forKey: phoneID)?.cancel()
        }
        rememberServices()
        if !busy, !online.isEmpty, before.isEmpty || notice?.level == .error { (notice, pairedHost, attempts) = (nil, nil, [:]) }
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

    private var next: WirelessEndpoint? {
        guard reconnects, !busy else { return nil }
        return Self.next(of: connections, sheet: pairing != nil, known: known, suspended: suspended, devices: devices, attempts: attempts)
    }

    nonisolated static func next(
        of endpoints: [WirelessEndpoint], sheet: Bool, known: Set<String>, suspended: Set<String>, devices: [Device],
        attempts: [String: Int]
    ) -> WirelessEndpoint? {
        // In the sheet, each attempt would clear the code which the user is writing
        guard !sheet, !devices.contains(where: { $0.state == .online }) else { return nil }
        return endpoints
            .filter { endpoint in
                known.contains(endpoint.phone) && !suspended.contains(endpoint.phone)
                    && !devices.contains { $0.state == .unauthorized && endpoint.matches($0) }
            }
            .min { attempts[$0.address, default: 0] < attempts[$1.address, default: 0] }
    }

    /// Also after a change of the setting
    func schedule() {
        guard let endpoint = next else { return retry = nil }
        guard retry?.endpoint != endpoint else { return } // adb tells every small change: the wait would never end
        let delay = [1, 5, 15, 45][min(attempts[endpoint.address, default: 0], 3)]
        retry = (endpoint, Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.retry = nil
            guard self.next == endpoint else { return self.schedule() }
            self.attempts[endpoint.address, default: 0] += 1
            self.connect(endpoint, alone: true)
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
        retry = nil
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
        notice = Notice(.info, "Stopped", "Choose a phone to try again.")
    }

    func pair(_ endpoint: WirelessEndpoint, code: String) { perform(endpoint, code: code, alone: false) }

    func connect(_ endpoint: WirelessEndpoint, alone: Bool = false) {
        // The user may have written the address of a phone already found
        perform(connections.first { $0.address == endpoint.address } ?? endpoint, code: nil, alone: alone)
    }

    nonisolated static func guid(_ answer: String) -> String? {
        guard let start = answer.range(of: "guid=")?.upperBound else { return nil }
        let guid = answer[start...].prefix { !$0.isWhitespace && $0 != "]" }
        return guid.isEmpty ? nil : String(guid)
    }

    private func perform(_ endpoint: WirelessEndpoint, code: String?, alone: Bool) {
        guard !busy else { return }
        retry = nil
        if !alone { suspended.remove(endpoint.phone) }
        (busy, pairedHost, target) = (true, nil, endpoint)
        notice = Notice(.working, code == nil ? "Connecting…" : "Pairing…", endpoint.address)
        action = Task { [weak self] in
            guard let self else { return }
            var paired = false
            do {
                var destination: WirelessEndpoint? = endpoint
                if let code {
                    // The code is an input: the arguments are visible to every other app
                    let (done, text) = try await Self.ask(["pair", endpoint.address], input: code)
                    try Task.checkCancellation()
                    guard done, text.contains("Successfully paired") else { throw PhoneError(Self.reason(text, pairing: true)) }
                    paired = true
                    let guid = Self.guid(text)
                    if let guid {
                        let phone = "\(guid).\(WirelessEndpoint.Kind.connect.rawValue)"
                        self.known.insert(phone)
                        self.pairedAgain(phone)
                        if let phoneID = WirelessEndpoint.phoneID(phone) { self.expected[phoneID] = .now + 600 }
                    }
                    self.notice = Notice(.working, "Paired. Looking for the phone…", "Keep Wireless debugging on.")
                    destination = nil
                    for _ in 0..<40 where destination == nil {
                        // adb may connect by itself
                        if let guid, let device = self.online.first(where: { $0.id.hasPrefix(guid + ".") }) { return self.finish(device, alone) }
                        destination = WirelessEndpoint.connection(afterPairing: endpoint.host, guid: guid, in: self.connections)
                        if destination == nil { try await Task.sleep(for: .milliseconds(200)) }
                    }
                }
                guard let destination else {
                    self.stopped(Notice(.warning, "Paired, but not connected", "Write the port shown at the top of the Wireless debugging page. The code is not needed anymore."))
                    self.pairedHost = endpoint.host
                    return
                }
                self.target = destination
                if let device = self.device(destination) { return self.finish(device, alone) }
                self.notice = Notice(.working, "Connecting…", destination.address)
                var (_, text) = try await Self.ask(["connect", destination.address])
                DebugLog.shared.add("adb connect: \(text)")
                if Self.isRefusal(text) { // twice: the Wi-Fi may have dropped in the middle of the first one
                    try await Task.sleep(for: .seconds(1))
                    (_, text) = try await Self.ask(["connect", destination.address])
                }
                try Task.checkCancellation()
                if Self.isRefusal(text), self.isKnown(destination), self.device(destination) == nil {
                    self.refused.insert(destination.phone)
                    if let phoneID = WirelessEndpoint.phoneID(destination.phone) { CompanionLink.shared.askToPair(phoneID) }
                    self.suspended.insert(destination.phone)
                    if self.pairing == nil { return self.stopped(nil) } // the QR code is already there, and says it all
                }
                // adb says "failed" with a success code too
                guard text.contains("connected to ") else { throw PhoneError(Self.reason(text, pairing: false)) }
                for _ in 0..<25 {
                    if let device = self.device(destination) { return self.finish(device, alone) }
                    if self.devices.contains(where: { $0.state == .unauthorized && destination.matches($0) }) {
                        throw PhoneError("The phone does not trust this Mac. Unlock it and allow debugging, or pair it again.")
                    }
                    try await Task.sleep(for: .milliseconds(200))
                }
                throw PhoneError(Self.reason("timeout", pairing: false))
            } catch {
                guard !Task.isCancelled else { return }
                if let target = self.target, let device = self.device(target) { return self.finish(device, alone) }
                let title = code == nil || paired ? "Could not connect" : "Could not pair"
                self.stopped(Notice(.error, title, error.localizedDescription))
                if paired { self.pairedHost = endpoint.host }
            }
        }
    }

    private func stopped(_ notice: Notice?) {
        (busy, action, target, self.notice) = (false, nil, nil, notice)
        schedule()
    }

    private func finish(_ device: Device, _ alone: Bool) {
        attempts = [:]
        stopped(Notice(.success, "\(device.name) is connected", address(device)))
        if opensAlone, opened == nil, !alone || mayOpenAlone { open(device) }
    }

    /// The phone answered, but does not trust the certificate of this Mac. adb gives no reason only then:
    /// "failed to connect to 192.168.1.2:43021", and not "failed to connect to '192.168.1.2:43021': Connection refused".
    nonisolated static func isRefusal(_ text: String) -> Bool {
        text.contains("failed to connect to ") && !text.contains("': ")
    }

    nonisolated static func reason(_ text: String, pairing: Bool) -> String {
        let port = pairing ? "the port in the window with the code" : "the port at the top of the Wireless debugging page"
        let refusal = !pairing && isRefusal(text)
        let text = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains(where: text.contains) }
        if has("no route", "unreachable", "not permitted") {
            return "The phone cannot be reached. Check the Wi-Fi, any VPN, and Local Network in the privacy settings of the Mac."
        }
        if has("refused") { return "The phone refuses the connection. Check that Wireless debugging is on, and \(port)." }
        if has("timed out", "timeout") || text.isEmpty { return "The phone does not answer. Check that both are on the same Wi-Fi network, and \(port)." }
        if has("wrong password", "invalid pairing") { return "The code is wrong or too old. Open a new one on the phone." }
        if refusal || has("authenticate", "not authorized") { return "The phone does not know this Mac. Pair it first." }
        if pairing { return "Keep the window with the code open on the phone, and check the code and its port." }
        return String(text.suffix(180))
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
        for _ in 0..<40 {
            if let device = online.first(where: { $0.phoneID == phoneID }) { return device }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return nil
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
