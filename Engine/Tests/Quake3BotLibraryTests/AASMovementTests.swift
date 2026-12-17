// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.4: movement predictions, and the rest of `be_aas_move.c`, give id's results to the last bit.
///
/// `bots-movement.txt` is id's code on `Reference/aas.py`'s room (`Reference/aasmove.py`): every movement verb of
/// `Reference/id/bots_movement.c`, with id's settings and again with some changed. `retail-aas-movement.tsv` sums up
/// id's code on three retail maps, 1,000 seeded predictions each with the other verbs, a row for each step with the
/// digest of what it wrote; its whole trace is `Reference/captures/retail-aas-movement.txt`, for finding a
/// difference.
@Suite("Area awareness movement prediction")
struct AASMovementTests {
    @Test("The made-up room's predictions are id's")
    func syntheticRoom() throws {
        let trace = try ReferenceTrace(named: "bots-movement.txt")
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(String(step.field(1).dropFirst()).gameBytes), to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        let assets = GameAssets(files: files)
        var replay = AASReplay(files: files) { path in try assets.map(at: path) }
        for step in trace.steps where !["force", "loose", "mount"].contains(step.verb) {
            let rows = try replay.run(step)
            #expect(rows == step.rows, "\(step)")
            if rows != step.rows { return }
        }
    }

    @Test(
        "1,000 predictions on each retail map are id's",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable),
        arguments: AASWorldTests.comparedMaps())
    func retailMap(_ name: String) throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-aas-movement.tsv", besideTestFile: #filePath)
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let assets = GameAssets(files: files)
        var replay = AASReplay(files: files) { path in try assets.map(at: path) }
        var isInMap = false
        var compared = 0
        for line in summary {
            let fields = ReferenceTrace.fields(of: line)
            guard let (step, expected) = Self.step(fields) else { continue }
            if step.verb == "loadmap" { isInMap = step.field(0) == "maps/\(name).bsp" }
            guard isInMap || step.verb == "botvar" else { continue }
            let rows = try replay.run(step)
            let found =
                step.verb == "loadmap"
                ? rows.filter { $0.first == "map" }.flatMap(\.self) : AASWorldTests.digest(of: rows)
            #expect(found == expected, "\(step)")
            if step.verb == "aaspredict" { compared += step.number(1) }
        }
        #expect(compared == 1000)
    }

    /// Returns the step a summary row names, and what the row keeps of the step's rows.
    ///
    /// A map's load keeps its `map` row whole; every other step keeps a digest of its rows
    /// (``AASWorldTests/digest(of:)``).
    ///
    /// - Parameter fields: The row's fields: the step's own, then the `map` row's or the digest's.
    /// - Returns: The step and the fields after it, or `nil` for an empty row.
    private static func step(_ fields: [String]) -> (ReferenceTrace.Step, [String])? {
        let count = fields.first == "loadmap" ? 2 : fields.count - 3
        guard count > 0 else { return nil }
        let text = ReferenceTrace.line(of: Array(fields.prefix(count)))
        guard let step = ReferenceTrace(lines: [Substring("> " + text)]).steps.first else { return nil }
        return (step, Array(fields.dropFirst(count)))
    }
}
