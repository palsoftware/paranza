// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import dnssd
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

    /// The pages with the 6 digits, open on this phone or on any. A phone which has scanned a QR code uses the name in it.
    static func codePages(of phoneID: String?, in endpoints: [Self]) -> [Self] {
        endpoints.filter {
            guard $0.kind == .pairing, let id = Self.phoneID("\($0.service).\(Kind.connect.rawValue)") else { return false }
            return phoneID == nil || id == phoneID
        }
    }

    /// What the user writes or pastes, as a pairing code
    static func code(_ text: String) -> String { String(text.filter("0123456789".contains).prefix(6)) }

    /// adb calls a phone by address or by name, sometimes with a dot at the end
    func matches(_ device: Device) -> Bool { kind == .connect && [address, id, "\(id)."].contains(device.id) }

    /// The network may still remember a phone as it was before, with a port which is closed: the name with the higher
    /// number, which is the longer one, is the last
    static func newestFirst(_ endpoints: [Self]) -> [Self] { endpoints.sorted { ($0.service.count, $0.service) > ($1.service.count, $1.service) } }

    /// Where to connect the phone just paired
    static func connection(afterPairing host: String, guid: String?, in endpoints: [Self]) -> Self? {
        newestFirst(endpoints.filter { endpoint in
            endpoint.kind == .connect && (guid.map { endpoint.phone == "\($0).\(endpoint.kind.rawValue)" } ?? (endpoint.host == host))
        }).first
    }

    /// An address written by the user
    static func parse(_ text: String, kind: Kind = .connect) -> Self? {
        guard let (_, host, number) = text.wholeMatch(of: #/\s*(\d+\.\d+\.\d+\.\d+)\s*:\s*(\d+)\s*/#)?.output,
            let first = IPv4Address(String(host))?.rawValue.first, 1..<224 ~= first, first != 127, // of a single device, and not this Mac
            let port = UInt16(number), port > 0
        else { return nil }
        return Self(kind: kind, service: "", host: String(host), port: Int(port))
    }
}

/// Finds the phones on the network, and follows them when they change address
@MainActor
final class WirelessBrowser {
    private struct Service: Hashable {
        let kind: WirelessEndpoint.Kind
        let name: String
    }

    var changed: ([WirelessEndpoint]) -> Void = { _ in }
    /// macOS does not let Paranza look at the local network
    var denied: (Bool) -> Void = { _ in }

    private var browsers: [WirelessEndpoint.Kind: NWBrowser] = [:]
    private var lookups: [Service: Lookup] = [:]
    private var endpoints: [Service: WirelessEndpoint] = [:]
    private var asking: Task<Void, Never>?

    func restart() {
        (lookups, endpoints) = ([:], [:])
        WirelessEndpoint.Kind.allCases.forEach(browse)
        asking?.cancel()
        // The system tells each change, but the Wi-Fi may lose what the phone announces
        asking = Task { [weak self] in
            for turn in 1... {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self else { return }
                for service in self.lookups.keys where self.endpoints[service] == nil || turn % 5 == 0 { self.look(up: service) }
            }
        }
    }

    /// A new search asks at once. An old one asks more and more rarely, and the Wi-Fi may lose the answer.
    func askForPairing() {
        if !lookups.keys.contains(where: { $0.kind == .pairing }) { browse(.pairing) }
    }

    private func browse(_ kind: WirelessEndpoint.Kind) {
        browsers[kind]?.cancel()
        let browser = NWBrowser(for: .bonjour(type: kind.rawValue, domain: "local."), using: NWParameters())
        browsers[kind] = browser
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browsers[kind] === browser else { return }
                switch state {
                case .ready: self.denied(false)
                case .failed(.dns(let error)), .waiting(.dns(let error)): if error == kDNSServiceErr_PolicyDenied { self.denied(true) }
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browsers[kind] === browser else { return }
                let services = Set(results.compactMap { result -> Service? in
                    guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                    return Service(kind: kind, name: name)
                })
                for gone in self.lookups.keys where gone.kind == kind && !services.contains(gone) {
                    (self.lookups[gone], self.endpoints[gone]) = (nil, nil)
                }
                for new in services where self.lookups[new] == nil { self.look(up: new) }
                self.tell()
            }
        }
        browser.start(queue: .main)
    }

    private func look(up service: Service) {
        lookups[service] = Lookup(service.name, service.kind.rawValue) { [weak self] host, port in
            guard let self, WirelessEndpoint.parse("\(host):\(port)") != nil else { return }
            self.endpoints[service] = WirelessEndpoint(kind: service.kind, service: service.name, host: host, port: port)
            self.tell()
        }
    }

    private func tell() { changed(endpoints.values.sorted { $0.id < $1.id }) }
}

/// The address and the port of a service, now and at each change, as long as this object lives. On the main thread.
/// NWBrowser gives only the name, and adb needs the address.
private final class Lookup {
    private var service: DNSServiceRef?
    private var address: DNSServiceRef?
    private var port = 0
    private let found: @MainActor (String, Int) -> Void

    init(_ name: String, _ type: String, found: @escaping @MainActor (String, Int) -> Void) {
        self.found = found
        let error = DNSServiceResolve(&service, 0, 0, name, type, "local.", { _, _, interface, error, _, host, port, _, _, context in
            guard error == kDNSServiceErr_NoError, let host, let context else { return }
            Unmanaged<Lookup>.fromOpaque(context).takeUnretainedValue().ask(host, Int(UInt16(bigEndian: port)), interface)
        }, Unmanaged.passUnretained(self).toOpaque())
        if error == kDNSServiceErr_NoError { DNSServiceSetDispatchQueue(service, .main) }
    }

    private func ask(_ host: UnsafePointer<CChar>, _ port: Int, _ interface: UInt32) {
        self.port = port
        if let address { DNSServiceRefDeallocate(address) }
        address = nil
        let error = DNSServiceGetAddrInfo(&address, 0, interface, DNSServiceProtocol(kDNSServiceProtocol_IPv4), host, { _, flags, _, error, _, address, _, context in
            guard error == kDNSServiceErr_NoError, flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, let address, let context else { return }
            let host = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { String(cString: inet_ntoa($0.pointee.sin_addr)) }
            let lookup = Unmanaged<Lookup>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { lookup.found(host, lookup.port) }
        }, Unmanaged.passUnretained(self).toOpaque())
        if error == kDNSServiceErr_NoError { DNSServiceSetDispatchQueue(address, .main) }
    }

    deinit {
        for query in [address, service] { if let query { DNSServiceRefDeallocate(query) } }
    }
}
