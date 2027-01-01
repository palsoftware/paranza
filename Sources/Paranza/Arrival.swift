// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit
import QuickLookThumbnailing

/// Tells on the phone what has arrived, with a notification to open it, share it or find it.
/// Nothing is installed: see notify/Notify.java.
enum Arrival {
    struct Item {
        let name: String // on the phone
        let source: URL
        let isFolder: Bool
    }

    /// How the apps of the phone may read a file
    struct Link: Equatable {
        let address: String
        let type: String
    }

    /// Before the file goes away: those of the other apps are deleted once sent
    static func picture(of items: [Item]) async -> Data? {
        guard items.count == 1, !items[0].isFolder else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: items[0].source, size: CGSize(width: 800, height: 800), scale: 1, representationTypes: .thumbnail)
        guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// Blocking. The files are on the phone in any case: without the notification nothing is lost.
    static func tell(_ items: [Item], picture: Data?, device: String) throws {
        let find = "content query --uri content://media/external/file --projection _id:mime_type:_display_name --where "
            + PhoneFile.quoted("relative_path='Download/Paranza/'")
        var links: [String: Link] = [:]
        // Android has often seen them already, but not always
        for command in [find, "content call --uri content://media --method scan_file --arg \(PhoneFile.folder) >/dev/null; " + find] {
            links = Self.links(in: try Adb.ask(["-s", device, "shell", command]).text)
            if items.allSatisfy({ $0.isFolder || links[$0.name] != nil }) { break }
        }
        let image = "/data/local/tmp/paranza-\(UUID().uuidString).png"
        var hasPicture = false
        if let picture {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: file) }
            try picture.write(to: file)
            hasPicture = try Adb.ask(["-s", device, "push", file.path, image]).done
        }
        try notify(arguments(items, links: links, picture: hasPicture ? image : ""), device)
        if hasPicture { try Adb.run("-s", device, "shell", "rm", image) }
    }

    /// Blocking. To call as soon as it is installed: the phone looks for the last one.
    static func tellInstalled(device: String) throws { try notify(["Installed from your Mac"], device) }

    private static func notify(_ arguments: [String], _ device: String) throws {
        let program = "/data/local/tmp/paranza-\(UUID().uuidString).jar"
        try Adb.run("-s", device, "push", Bundle.main.resourceURL!.appendingPathComponent("notify.jar").path, program)
        let words = arguments.map(PhoneFile.quoted).joined(separator: " ")
        try Adb.run("-s", device, "shell", "CLASSPATH=\(program) app_process / Notify \(words); rm \(program)")
    }

    /// For Notify.java
    static func arguments(_ items: [Item], links: [String: Link], picture: String) -> [String] {
        let one = items.count == 1
        let found = items.compactMap { links[$0.name] }
        // Never share only a part of them. shortcut: no Share above 100 files, pass them in a file if somebody needs it
        let shared = found.count == items.count && found.count <= 100 ? found : []
        return [
            one ? items[0].name : "\(items.count) files",
            one ? "Arrived from your Mac" : items.prefix(20).map(\.name).joined(separator: ", "),
            picture,
            "Download/Paranza" + (one && items[0].isFolder ? "/" + items[0].name : ""),
            commonType(shared.map(\.type)),
        ] + shared.map(\.address)
    }

    /// From the answer of the phone: the name comes last, since it may contain anything. No type: a folder.
    static func links(in list: String) -> [String: Link] {
        var links: [String: Link] = [:]
        for row in list.split(separator: "\n") {
            guard let match = row.firstMatch(of: #/^Row: \d+ _id=(\d+), mime_type=(.*?), _display_name=(.*)$/#), match.2 != "NULL" else { continue }
            let table = switch match.2.prefix(while: { $0 != "/" }) {
            case "image": "images/media"
            case "video": "video/media"
            case "audio": "audio/media"
            default: "file"
            }
            // Unknown to Android: let the user choose among all the apps
            let type = match.2 == "application/octet-stream" ? "*/*" : String(match.2)
            links[String(match.3)] = Link(address: "content://media/external/\(table)/\(match.1)", type: type)
        }
        return links
    }

    static func commonType(_ types: [String]) -> String {
        if Set(types).count == 1 { return types[0] }
        let kinds = Set(types.map { $0.prefix { $0 != "/" } })
        return kinds.count == 1 ? "\(kinds.first!)/*" : "*/*"
    }
}
