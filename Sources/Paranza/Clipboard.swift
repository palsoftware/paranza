// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// Decides what goes from one clipboard to the other. What it knows stays in memory: never log it.
struct SharedClipboard {
    /// Why a text is put in the clipboard of the phone
    enum Use {
        case copied // on the Mac
        case pasted // with Cmd+V
        case typed // a character which the phone cannot type
        case putBack // what was there before that character
    }

    /// What to leave in the phone after a typed character; nil if unknown
    private(set) var phoneText: String?
    private var sent: [(number: UInt64, text: String, use: Use, received: TimeInterval?)] = []
    private var number: UInt64 = 0

    /// What a password manager marks as secret, and files, whose text is only their name
    static func maySend(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains(.string) && Set(types).isDisjoint(with: [
            .fileURL, .init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType"),
        ])
    }

    static func maySend(_ text: String) -> Bool { !text.isEmpty && text.utf8.count <= ControlMessage.maxPasteLength }

    /// The number of the message: the phone sends it back
    mutating func send(_ text: String, _ use: Use) -> UInt64 {
        number += 1
        sent.append((number, text, use, nil))
        if use != .typed { phoneText = text }
        return number
    }

    mutating func received(_ number: UInt64, at now: TimeInterval) {
        for i in sent.indices where sent[i].number <= number && sent[i].received == nil { sent[i].received = now }
    }

    /// Whether a text which comes from the phone was copied there, and goes to the Mac. If not, it is one
    /// of ours: Android tells every change, a little after the server has received it.
    mutating func arrived(_ text: String, at now: TimeInterval) -> Bool {
        sent.removeAll { $0.received.map { now - $0 > 1 } ?? false }
        guard !text.isEmpty, !sent.contains(where: { $0.text == text }) else { return false }
        // The phone had not received these yet, so they come after this text
        let later = sent.filter { $0.received == nil }.map(\.use)
        if later.contains(.copied) { return false }
        if !later.contains(.pasted) { phoneText = text }
        return true
    }

    /// A text of ours is on its way to put back what the phone had before the last one copied there
    var crossed: Bool { sent.contains { $0.received == nil && $0.use == .putBack } }

    /// Copied on the Mac while a typed character is still being pasted: it goes when that is done
    mutating func putBackInstead(_ text: String) { phoneText = text }

    /// Found in the phone at the start, unless something has already replaced it
    mutating func found(_ text: String) { if phoneText == nil, number == 0 { phoneText = text } }
}

/// One clipboard for the Mac and the phone. On the main thread.
final class ClipboardSync {
    static let enabledKey = "shareClipboard"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// macOS would ask at every copy, or always answer no: then only Cmd+V reads the clipboard
    static var blocked: Bool {
        if #available(macOS 15.4, *) { [.ask, .alwaysDeny].contains(NSPasteboard.general.accessBehavior) } else { false }
    }
    static let privacySettings = "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"

    private let board = NSPasteboard.general
    // The question of macOS, or an app slow to give what it has copied, must not stop the video
    private let reader = DispatchQueue(label: "clipboard")
    private weak var phone: Phone?
    /// This is surely the phone of the user: see CompanionLink.isReal. Until then, only Cmd+V sends what is copied on the Mac.
    var trusted = false { didSet { if trusted, !oldValue { seen = nil } } }
    private var shared = SharedClipboard()
    private var seen: Int? // the last change of the clipboard of the Mac which needs nothing more
    private var timer: Timer?
    private var puttingBack: DispatchWorkItem?

    func start(_ phone: Phone) {
        stop()
        self.phone = phone
        trusted = !Device(id: phone.serial).wireless
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.check() } // macOS does not tell
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func stop() {
        timer?.invalidate()
        puttingBack?.cancel()
        (phone, timer, puttingBack, seen, shared) = (nil, nil, nil, nil, SharedClipboard())
    }

    /// Every message to the phone passes here, to recognize it when it comes back
    func outgoing(_ message: ControlMessage) -> ControlMessage {
        guard case let .clipboard(text, use, _) = message else { return message }
        if use == .typed { putBackSoon() }
        return .clipboard(text, use, number: shared.send(text, use))
    }

    func incoming(_ news: ClipboardNews, from phone: Phone) {
        guard phone === self.phone else { return }
        let now = ProcessInfo.processInfo.systemUptime
        switch news {
        case let .received(number): shared.received(number, at: now)
        case let .copied(text):
            guard shared.arrived(text, at: now) else { return }
            if shared.crossed { putBackSoon() }
            // The same text may have styles and pictures on the Mac
            guard Self.blocked || board.string(forType: .string) != text else { return }
            seen = board.clearContents()
            board.setString(text, forType: .string)
        }
    }

    private func check() {
        guard let phone, Self.enabled else { return seen = nil }
        let count = board.changeCount
        guard count != seen else { return }
        seen = count
        guard !Self.blocked, trusted, SharedClipboard.maySend(board.types ?? []) else { return look(in: phone) }
        reader.async { [self] in
            let text = board.string(forType: .string) ?? ""
            DispatchQueue.main.async { [self] in
                // macOS has just asked, for the first time. From the run loop: here the alert would stop the video
                if Self.blocked { RunLoop.main.perform { self.explain() } }
                guard phone === self.phone, Self.enabled, trusted, count == board.changeCount else { return }
                guard SharedClipboard.maySend(text) else { return look(in: phone) }
                if puttingBack != nil { return shared.putBackInstead(text) }
                phone.send(outgoing(.clipboard(text, .copied)))
            }
        }
    }

    /// What the phone already has, to put it back after a typed character
    private func look(in phone: Phone) {
        guard shared.phoneText == nil else { return }
        Thread.detachNewThread { [weak self] in
            guard let text = phone.clipboard() else { return }
            DispatchQueue.main.async { if self?.phone === phone { self?.shared.found(text) } }
        }
    }

    /// The app on the phone reads its clipboard a little after it is told to paste, and does not say when
    private func putBackSoon() {
        guard Self.enabled else { return }
        puttingBack?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            puttingBack = nil
            guard Self.enabled, let text = shared.phoneText, SharedClipboard.maySend(text) else { return }
            phone?.send(outgoing(.clipboard(text, .putBack)))
        }
        puttingBack = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func explain() {
        let alert = NSAlert()
        alert.messageText = "To share the clipboard, Paranza must always be allowed to read it"
        alert.informativeText = """
            In System Settings › Privacy & Security › Paste from Other Apps, choose Allow for Paranza.
            Without it, Cmd+V still pastes on the phone what you copy on the Mac.
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: Self.privacySettings)!) }
    }
}
