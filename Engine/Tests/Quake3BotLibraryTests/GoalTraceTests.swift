// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.5, the goal, movement and weapon half: the library's item and weapon configurations, level items, goal
/// choices, moves and weapon choices give id's values, inputs and messages (`be_ai_goal.c`, `be_ai_move.c`,
/// `be_ai_weap.c`, `be_ea.c`).
///
/// `bots-goals.txt` is id's code on made-up files (`Reference/id/scripts/bots-goals.script`): the library set up
/// with item and weapon configurations holding every kind of field and every mistake id reports, then weights,
/// states, avoid times and weapon choices without a map. `retail-bot-goals.tsv` sums up id's library on three
/// retail maps: the level items, their entities, long-term and nearby goals for five retail bots, their weapon
/// choices, and bots walking between level items, a row for each step with the digest of what it wrote; its whole
/// trace is `Reference/captures/retail-bot-goals.txt`.
@Suite("Bot goals, movement and weapons")
struct GoalTraceTests {
    @Test("Made-up item and weapon configurations give id's values and messages")
    func syntheticFiles() throws {
        let trace = try ReferenceTrace(named: "bots-goals.txt")
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(String(step.field(1).dropFirst()).gameBytes), to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        var replay = GoalReplay(files: files)
        var differences = 0
        for step in trace.steps where !["force", "loose", "mount"].contains(step.verb) {
            let rows = try replay.run(step)
            #expect(rows == step.rows, "line \(step.line): \(step.verb) \(step.fields.prefix(3))")
            if rows != step.rows { differences += 1 }
            if differences >= 5 { return }
        }
    }

    @Test(
        "Goals, moves and weapons on retail maps are id's", .tags(.retailData, .parity),
        .enabled(if: RetailData.isAvailable))
    func retailMaps() throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-bot-goals.tsv")
        let workspace = try TemporaryWorkspace()
        var replay = GoalReplay(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        var maps = 0
        var differences = 0
        for line in summary {
            let fields = ReferenceTrace.fields(of: line)
            guard fields.count > 3 else { continue }
            let text = ReferenceTrace.line(of: Array(fields.dropLast(3)))
            guard let step = ReferenceTrace(lines: [Substring("> " + text)]).steps.first else { continue }
            if step.verb == "loadmap" {
                maps += 1
                if maps > Self.comparedMapCount { break }
            }
            let digest = ScriptTraceTests.digest(of: try replay.run(step))
            #expect(digest == Array(fields.suffix(3)), "\(text)")
            if digest != Array(fields.suffix(3)) { differences += 1 }
            if differences >= 5 { return }
        }
        #expect(maps >= Self.comparedMapCount)
    }

    /// The number of retail maps a run compares, in the capture's order: the first, `q3dm1`, without
    /// optimisation, and all three in a release build.
    static var comparedMapCount: Int {
        #if DEBUG
            1
        #else
            3
        #endif
    }
}
