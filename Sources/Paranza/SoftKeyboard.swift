// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import Foundation

/// Tells whether the keyboard of Android is open, asking a shell which waits on the phone: about
/// 50 ms over Wi-Fi. The event log would tell by itself, but not on every phone.
final class SoftKeyboard {
    private final class Question {
        var answer: ((Bool) -> Void)?
        init(_ answer: @escaping (Bool) -> Void) { self.answer = answer }
        func reply(_ open: Bool) {
            answer?(open)
            answer = nil
        }
    }

    private let questions = Pipe()
    private var waiting: [Question] = [] // only on the main thread, like all the rest
    private var ended = false

    init(serial: String) throws {
        // adb may end while we write: this must not kill the app
        _ = fcntl(questions.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let answers = Pipe()
        try Adb.launch(
            "-s", serial, "shell",
            "while read -r _; do dumpsys input_method 2>/dev/null | grep -m1 -oE 'mInputShown=[a-z]+' || echo unknown; done",
            input: questions, output: answers)
        var partial = ""
        answers.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            partial += String(decoding: data, as: UTF8.self)
            let lines = partial.components(separatedBy: "\n")
            partial = lines.last!
            let states = lines.dropLast().map(Self.isOpen)
            DispatchQueue.main.async {
                guard let self else { return }
                for state in states where !self.waiting.isEmpty { self.waiting.removeFirst().reply(state) }
                if data.isEmpty { self.end() }
            }
        }
    }

    deinit {
        try? questions.fileHandleForWriting.close() // ends the shell on the phone too
        waiting.forEach { $0.reply(true) }
    }

    /// Without a clear answer it is open: a key which types too much is better than one which
    /// leaves the app in the middle of a sentence
    static func isOpen(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces) != "mInputShown=false" }

    func ask(_ answer: @escaping (_ open: Bool) -> Void) {
        guard !ended, (try? questions.fileHandleForWriting.write(contentsOf: [10])) != nil else { return answer(true) }
        let question = Question(answer)
        waiting.append(question)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { question.reply(true) }
    }

    private func end() {
        ended = true
        waiting.forEach { $0.reply(true) }
        waiting = []
    }
}
