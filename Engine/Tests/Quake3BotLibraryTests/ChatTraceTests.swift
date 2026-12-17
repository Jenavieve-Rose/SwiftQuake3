// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.5, the chat-matching half: the bots' chat gives id's lists, matches, lines, replies and messages
/// (`be_ai_chat.c`).
///
/// `bots-chat.txt` is id's code on made-up files (`Reference/bots_chat.py`): synonyms, random strings, match
/// templates, reply chats and initial chats with every kind of entry and every mistake id's loaders report, read and
/// dumped; matches with their variables; synonyms, white space and searches; chat states and their files and
/// console queues; and opening lines and replies built with drawn random numbers, measured, sent and taken.
/// `retail-bot-chat.tsv` sums up id's library on the retail `syn.c`, `rnd.c`, `match.c` and `rchat.c`, every chat of
/// every retail `bots/*_t.c` and a list of replies, a row for each step with the digest of what it wrote; its whole
/// trace is `Reference/captures/retail-bot-chat.txt`.
@Suite("Bot chat")
struct ChatTraceTests {
    @Test("Made-up chat files give id's lists, lines and messages")
    func syntheticFiles() throws {
        let trace = try ReferenceTrace(named: "bots-chat.txt")
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(String(step.field(1).dropFirst()).gameBytes), to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        var replay = ChatReplay(files: files)
        var differences = 0
        for step in trace.steps where !["force", "loose", "mount"].contains(step.verb) {
            let rows = replay.run(step)
            #expect(rows == step.rows, "line \(step.line): \(step.verb) \(step.fields.prefix(3))")
            if rows != step.rows { differences += 1 }
            if differences >= 5 { return }
        }
    }

    @Test(
        "Every retail chat file gives id's lines and replies",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
    func retailFiles() throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-bot-chat.tsv")
        let workspace = try TemporaryWorkspace()
        var replay = ChatReplay(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        var compared = 0
        var differences = 0
        for line in summary {
            let fields = ReferenceTrace.fields(of: line)
            guard fields.count > 3 else { continue }
            let text = ReferenceTrace.line(of: Array(fields.dropLast(3)))
            guard let step = ReferenceTrace(lines: [Substring("> " + text)]).steps.first else { continue }
            let digest = ScriptTraceTests.digest(of: replay.run(step))
            #expect(digest == Array(fields.suffix(3)), "\(text)")
            compared += 1
            if digest != Array(fields.suffix(3)) { differences += 1 }
            if differences >= 5 { return }
        }
        #expect(compared == summary.count)
    }
}
