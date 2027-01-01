// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import SwiftUI

/// The names of the files on the phone, which does not accept all those of the Mac
enum PhoneFile {
    static let folder = "/sdcard/Download/Paranza/"

    /// Android refuses these, and control characters. The ":" are the slashes of a date in the Finder.
    private static func refused(_ character: Character) -> Bool {
        "\"*/:<>?\\|".contains(character) || character.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
    }

    static func accepted(_ name: String) -> Bool { !name.contains(where: refused) && name.utf8.count <= 255 }

    /// A name which the phone accepts, and not one of those taken, in lowercase: Android does not
    /// tell "A" from "a". Accents are joined to their letter, or the search of Android would miss them.
    static func name(_ name: String, taken: Set<String> = []) -> String {
        let clean = String(name.map { refused($0) ? "-" : $0 }).precomposedStringWithCanonicalMapping as NSString
        let hasExtension = 1...20 ~= clean.pathExtension.utf8.count
        let end = hasExtension ? "." + clean.pathExtension : ""
        let start = hasExtension ? clean.deletingPathExtension : clean as String
        precondition(clean.length > 0, "it would be the whole folder")
        let taken = taken.union([".", ".."]) // they are folders of the phone: never write or delete there
        for copy in 1... {
            let end = (copy == 1 ? "" : " \(copy)") + end
            var short = start
            while short.utf8.count + end.utf8.count > 255 { short.removeLast() }
            if !taken.contains((short + end).lowercased()) { return short + end }
        }
        fatalError("there is always another number")
    }

    /// The same folder or, if the phone would refuse some names inside it, a copy with other names
    static func acceptable(_ folder: URL, copyIn temporary: URL) throws -> URL {
        let files = FileManager.default
        func inside(_ folder: URL) -> [URL] {
            files.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        }
        if inside(folder).allSatisfy({ accepted($0.lastPathComponent) }) { return folder }
        let copy = temporary.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: temporary, withIntermediateDirectories: true)
        try files.copyItem(at: folder, to: copy) // on the same disk it takes no space
        for file in inside(copy).reversed() where !accepted(file.lastPathComponent) { // what is in a folder before the folder
            let parent = file.deletingLastPathComponent()
            let taken = Set(try files.contentsOfDirectory(atPath: parent.path).map { $0.lowercased() })
            try files.moveItem(at: file, to: parent.appendingPathComponent(name(file.lastPathComponent, taken: taken)))
        }
        return copy
    }

    /// For the shell of the phone
    static func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

/// A window where to drop files, also those which another app has yet to write, like Photos
class DropWindow: NSWindow {
    /// The phone they are for, or nil to refuse them
    var receiver: () -> Device? = { nil }

    func acceptFiles() {
        registerForDraggedTypes([.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    }

    private func files(_ drag: NSDraggingInfo) -> [URL] {
        drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    private func promises(_ drag: NSDraggingInfo) -> [NSFilePromiseReceiver] {
        drag.draggingPasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
    }

    @objc func draggingEntered(_ drag: NSDraggingInfo) -> NSDragOperation {
        guard receiver() != nil, !files(drag).isEmpty || !promises(drag).isEmpty else { return [] }
        Phones.shared.dropping = self
        return .copy
    }

    @objc func draggingUpdated(_ drag: NSDraggingInfo) -> NSDragOperation { Phones.shared.dropping === self ? .copy : [] }
    @objc func draggingExited(_ drag: NSDraggingInfo?) { Phones.shared.dropping = nil }
    @objc func draggingEnded(_ drag: NSDraggingInfo) { Phones.shared.dropping = nil }

    @objc func performDragOperation(_ drag: NSDraggingInfo) -> Bool {
        Phones.shared.dropping = nil
        guard let device = receiver() else { return false }
        let files = files(drag)
        if files.isEmpty { Phones.shared.send(promises(drag), to: device) } else { Phones.shared.send(files, to: device) }
        return true
    }
}

/// Over the phone, while files are dropped there and sent. It never takes the clicks.
final class DropNotice: NSWindow {
    private var hide: Task<Void, Never>?
    private var last: Phones.Notice?
    private var lastCompanion: Phones.Notice?
    private var wasDropping = false

    init() {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = .fullScreenAuxiliary
        contentView = NSHostingView(rootView: Content())
    }

    /// At every change of the phones, even if nothing is dropped or sent
    func update(over phone: NSWindow) {
        let (transfer, dropping) = (Phones.shared.transfer, Phones.shared.dropping === phone)
        let companion = Phones.shared.companion
        guard transfer != last || companion != lastCompanion || dropping != wasDropping else { return }
        let news = transfer != last
        (last, lastCompanion, wasDropping) = (transfer, companion, dropping)
        if dropping || transfer?.level == .working {
            show(over: phone)
        } else if news, let transfer {
            Phones.shared.companion = nil // the files matter more
            lastCompanion = nil
            show(over: phone)
            hide(after: transfer.level == .success ? 3 : 8)
        } else if companion != nil {
            show(over: phone)
            hide(after: 3)
        } else {
            hide(after: 0) // the files went away without being dropped
        }
    }

    private func show(over phone: NSWindow) {
        hide?.cancel()
        guard phone.isVisible, !phone.isMiniaturized else { return }
        setFrame(phone.frame, display: true)
        if parent == nil { phone.addChildWindow(self, ordered: .above) }
    }

    private func hide(after seconds: Double) {
        hide?.cancel()
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.parent?.removeChildWindow(self)
            self.orderOut(nil)
            self.lastCompanion = nil
            Phones.shared.companion = nil
        }
    }

    private struct Content: View {
        @ObservedObject private var phones = Phones.shared

        var body: some View {
            let dropping = phones.dropping != nil
            let notice = dropping
                ? Phones.Notice(.info, "Drop to send to the phone", "Files go to Download › Paranza, and APKs are installed.")
                : phones.transfer
            VStack { // at the top: at the bottom Android asks to confirm an installation, and it does not wait
                if !dropping, phones.transfer?.level != .working, let companion = phones.companion {
                    HStack(spacing: 8) {
                        Mascot(pose: companion.pose).frame(width: 24, height: 20).id(companion.pose).accessibilityHidden(true)
                        Text(companion.title).font(.callout)
                    }
                    .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 14))
                    .background(.ultraThinMaterial, in: Capsule())
                    .opacity(0.8)
                } else if let notice {
                    NoticeRow(notice: notice, pose: notice.pose)
                        .padding(14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Spacer()
            }
            .padding(EdgeInsets(top: 44, leading: 20, bottom: 20, trailing: 20))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if dropping { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 4) }
            }
        }
    }
}
