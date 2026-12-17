// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.5, the fuzzy-weight half: characters, fuzzy weights and the genetic selection give id's values, draws and
/// messages (`be_ai_char.c`, `be_ai_weight.c`, `be_ai_gen.c`).
///
/// `bots-weights.txt` is id's code on made-up files (`Reference/id/scripts/bots-weights.script`): characters loaded
/// at every kind of skill, from the cache, from the default character and with `bot_reloadcharacters`, every getter
/// and every mistake id reports; weight files with every kind of case and every mistake, evaluated, drawn, evolved,
/// interbred and scaled; the caches filled; and the genetic selection. `retail-bot-ai.tsv` sums up id's library on
/// every retail character at six skills and on every retail weight file, a row for each step with the digest of
/// what it wrote; its whole trace is `Reference/captures/retail-bot-ai.txt`.
@Suite("Bot characters and weights")
struct IntelligenceTraceTests {
    @Test("Made-up characters and weights give id's values and messages")
    func syntheticFiles() throws {
        let trace = try ReferenceTrace(named: "bots-weights.txt")
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(String(step.field(1).dropFirst()).gameBytes), to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        var replay = IntelligenceReplay(files: files)
        var differences = 0
        for step in trace.steps where !["force", "loose", "mount"].contains(step.verb) {
            let rows = replay.run(step)
            #expect(rows == step.rows, "line \(step.line): \(step.verb) \(step.fields.prefix(3))")
            if rows != step.rows { differences += 1 }
            if differences >= 5 { return }
        }
    }

    @Test(
        "Every retail character and weight file gives id's values",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
    func retailFiles() throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-bot-ai.tsv")
        let workspace = try TemporaryWorkspace()
        var replay = IntelligenceReplay(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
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
