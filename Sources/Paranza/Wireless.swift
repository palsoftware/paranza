// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import AppKit
import Network

/// What a phone with Wireless debugging announces on the network
struct WirelessEndpoint: Identifiable, Hashable {
    enum Kind: String, CaseIterable {
        case connect = "_adb-tls-connect._tcp"
        case pairing = "_adb-tls-pairing._tcp" // only while the phone shows a code, or has scanned ours
    }

    let kind: Kind
    let service: String
    let host: String
    let port: Int

    var id: String { "\(service).\(kind.rawValue)" } // how adb calls it too
    var address: String { "\(host):\(port)" }
    /// The same after Wireless debugging is turned off and on, when the network may add " (2)" to the name
    var phone: String { "\(service.replacing(#/ \(\d+\)$/#, with: "")).\(kind.rawValue)" }

    /// "adb-1234-abcdef._adb-tls-connect._tcp" is the phone with the serial 1234
    static func phoneID(_ phone: String) -> String? {
        phone.wholeMatch(of: #/adb-(.+)-[^-]+\._adb-tls-connect\._tcp/#).map { String($0.1) }
    }

    /// The page with the 6 digits, open on this phone. A phone which has scanned a QR code uses the name in it.
    static func codePage(of phoneID: String, in endpoints: [Self]) -> Self? {
        endpoints.first { $0.kind == .pairing && Self.phoneID("\($0.service).\(Kind.connect.rawValue)") == phoneID }
    }

    func matches(_ device: Device) -> Bool {
        kind == .connect && (device.id == address || (!service.isEmpty && (device.id == id || device.id == id + ".")))
    }

    /// The port for pairing lasts a moment: then connect to the other one, of the same phone
    static func connection(afterPairing host: String, guid: String?, in endpoints: [Self]) -> Self? {
        let candidates = endpoints.filter { $0.kind == .connect && $0.host == host }
        if let guid { return candidates.first { $0.service == guid } }
        return candidates.count == 1 ? candidates[0] : nil
    }

    /// An address written by the user
    static func parse(_ input: String, kind: Kind = .connect) -> Self? {
        let fields = input.split(separator: ":", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard fields.count == 2, fields[0].split(separator: ".").count == 4, let address = IPv4Address(fields[0]),
            !address.isLoopback, !address.isMulticast, ![0, 255].contains(address.rawValue[0]),
            fields[1].allSatisfy({ $0.isASCII && $0.isNumber }), let port = Int(fields[1]), 1...65535 ~= port
        else { return nil }
        return Self(kind: kind, service: "", host: fields[0], port: port)
    }
}

/// Finds the phones on the network, and follows them when they change address
@MainActor
final class WirelessBrowser: NSObject, @preconcurrency NetServiceDelegate {
    var changed: ([WirelessEndpoint]) -> Void = { _ in }
    /// macOS does not let Paranza look at the local network
    var denied: (Bool) -> Void = { _ in }

    private var endpoints: [WirelessEndpoint] = []
    private var browsers: [WirelessEndpoint.Kind: NWBrowser] = [:]
    private var pending: [String: NetService] = [:]
    private var retries: [String: Task<Void, Never>] = [:]
    private var found: [String: (kind: WirelessEndpoint.Kind, name: String)] = [:]
    private var generation = 0

    func restart() {
        generation += 1
        browsers.values.forEach { $0.cancel() }
        for id in found.keys { forget(id) }
        endpoints = []
        for kind in WirelessEndpoint.Kind.allCases { browsers[kind] = browse(kind) }
    }

    /// A new search asks at once. An old one asks more and more rarely, and the Wi-Fi may lose what the phone announces.
    func askForPairing() {
        guard !found.values.contains(where: { $0.kind == .pairing }) else { return }
        browsers[.pairing]?.cancel()
        browsers[.pairing] = browse(.pairing)
    }

    private func browse(_ kind: WirelessEndpoint.Kind) -> NWBrowser {
        let current = generation
        let browser = NWBrowser(for: .bonjour(type: kind.rawValue, domain: "local."), using: NWParameters())
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, current == self.generation else { return }
                switch state {
                case .ready: self.denied(false)
                case .failed(.dns(-65570)), .waiting(.dns(-65570)): self.denied(true) // kDNSServiceErr_PolicyDenied
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self, current == self.generation else { return }
                let names = Set(results.compactMap { result -> String? in
                    if case let .service(name, _, _, _) = result.endpoint { name } else { nil }
                })
                for (id, service) in self.found where service.kind == kind && !names.contains(service.name) {
                    self.forget(id)
                    self.endpoints.removeAll { $0.id == id }
                }
                self.changed(self.endpoints)
                for name in names where self.found["\(name).\(kind.rawValue)"] == nil {
                    self.found["\(name).\(kind.rawValue)"] = (kind, name)
                    self.resolve("\(name).\(kind.rawValue)")
                }
            }
        }
        browser.start(queue: .main)
        return browser
    }

    private func forget(_ id: String) {
        retries.removeValue(forKey: id)?.cancel()
        pending.removeValue(forKey: id)?.stop()
        found[id] = nil
    }

    private func resolve(_ id: String) {
        guard let (kind, name) = found[id] else { return }
        pending[id]?.stop()
        let service = NetService(domain: "local.", type: kind.rawValue + ".", name: name)
        pending[id] = service
        service.delegate = self
        service.resolve(withTimeout: kind == .pairing ? 2 : 4) // the user is waiting with the code in hand
    }

    func netServiceDidResolveAddress(_ sender: NetService) { finish(sender) }
    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) { finish(sender) }

    private func finish(_ service: NetService) {
        guard let id = pending.first(where: { $0.value === service })?.key, let (kind, name) = found[id] else { return }
        pending[id] = nil
        let hosts = (service.addresses ?? []).compactMap(Self.ipv4)
        let endpoint = hosts.first { WirelessEndpoint.parse("\($0):\(service.port)") != nil }
            .map { WirelessEndpoint(kind: kind, service: name, host: $0, port: service.port) }
        service.stop()
        if let endpoint, !endpoints.contains(endpoint) {
            endpoints = (endpoints.filter { $0.id != id } + [endpoint]).sorted { $0.id < $1.id }
            changed(endpoints)
        }
        // The port changes without any notice when Wireless debugging is turned off and on
        retries[id]?.cancel()
        retries[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(endpoint != nil ? 25 : kind == .pairing ? 0.5 : 5))
            if !Task.isCancelled { self?.resolve(id) }
        }
    }

    private static func ipv4(_ address: Data) -> String? {
        guard address.count >= MemoryLayout<sockaddr_in>.size else { return nil }
        let address = address.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
        return address.sin_family == AF_INET ? String(cString: inet_ntoa(address.sin_addr)) : nil
    }
}
