// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import Foundation

/// A phone as adb sees it. The same phone is there twice when it has both the cable and the Wi-Fi.
struct Device: Identifiable, Hashable {
    enum State { case online, offline, unauthorized }

    let id: String // the serial for adb
    var state = State.offline
    var name = ""
    var serial = "" // of the phone itself, the same with the cable and over Wi-Fi
    var version = "" // of Android

    /// The cable and the Wi-Fi have another id, the phone is the same. Some makers leave a serial which is not one.
    var phoneID: String { serial.isEmpty || serial == "unknown" || "0123456789abcdef".hasPrefix(serial.lowercased()) ? id : serial }
    var wireless: Bool { id.contains(#/:|\._adb/#) }

    /// The answer of "host:track-devices-l"
    static func parse(_ list: String) -> [Device] {
        // The name has a space in "adb-1234-abcd (2)._adb-tls-connect._tcp": when the network still remembers the one before
        list.matches(of: #/(?m)^(\S+(?: \(\d+\)\S*)?)\s+(\w+)(.*)$/#).map { line in
            let model = line.3.firstMatch(of: #/model:(\S+)/#)?.1.replacing("_", with: " ")
            let states = ["device": State.online, "unauthorized": .unauthorized]
            return Device(id: String(line.1), state: states[String(line.2)] ?? .offline, name: model.map { String($0) } ?? String(line.1))
        }
    }

    /// What adb does not tell in the list. The dots keep the empty lines in place.
    static let question =
        "echo .; getprop ro.serialno; getprop ro.build.version.release; settings get global device_name; getprop ro.product.marketname; echo ."

    mutating func complete(with answer: String) {
        let lines = answer.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count == 6 else { return }
        (serial, version) = (lines[1], lines[2])
        name = lines[3...4].first { !$0.isEmpty && $0 != "null" } ?? name
    }

    /// The phones now, and at every change, on the main thread. It never ends.
    static func watch(_ onChange: @escaping ([Device], _ problem: String?) -> Void) {
        Thread.detachNewThread {
            func tell(_ devices: [Device], _ problem: String? = nil) {
                DispatchQueue.main.async { onChange(devices, problem) }
            }
            while true {
                do {
                    try Adb.start()
                    let fd = try Adb.request("host:track-devices-l")
                    defer { close(fd) }
                    var known: [String: Device] = [:]
                    while let header = Phone.read(fd, 4), let length = Int(String(decoding: header, as: UTF8.self), radix: 16),
                        let list = Phone.read(fd, length) {
                        let devices = parse(String(decoding: list, as: UTF8.self)).map { device in
                            guard device.state == .online else { return device }
                            if let same = known[device.id] { return same }
                            var device = device
                            func ask() throws -> String { try Adb.run("-s", device.id, "shell", question) }
                            // Twice: without an answer, the same phone would look like another one
                            if let answer = (try? ask()) ?? (try? ask()) {
                                device.complete(with: answer)
                                known[device.id] = device
                            }
                            return device
                        }
                        known = known.filter { id, _ in devices.contains { $0.id == id && $0.state == .online } }
                        tell(devices)
                    }
                    tell([]) // the adb server has ended: start it again
                } catch {
                    tell([], error.localizedDescription)
                }
                sleep(2)
            }
        }
    }
}
