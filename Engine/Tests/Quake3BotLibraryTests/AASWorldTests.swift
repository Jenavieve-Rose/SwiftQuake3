// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.2: the area awareness system loads files and answers queries as id's `be_aas_file.c`, `be_aas_sample.c`,
/// `be_aas_entity.c` and `be_aas_bspq3.c` do, to the last bit.
///
/// `bots-aas.txt` is id's code on files `Reference/aas.py` makes: every way a load fails, a file in an archive, an
/// older version, a short file, a room's queries and entities. `retail-aas.tsv` sums up id's code on three retail
/// maps, a row for each step with the digest of what it wrote; its whole trace is
/// `Reference/captures/retail-aas.txt`, for finding a difference.
@Suite("Area awareness files and queries")
struct AASWorldTests {
    @Test("Made-up files load, fail and answer as id's code does")
    func syntheticFiles() throws {
        let trace = try ReferenceTrace(named: "bots-aas.txt")
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "pak" || step.verb == "loose" {
            var contents = Data(Self.contents(step.field(1)))
            if step.verb == "pak" {
                var builder = ZipBuilder()
                for index in stride(from: 1, to: step.fields.count, by: 2) {
                    builder.add(step.field(index), Self.contents(step.field(index + 1)))
                }
                contents = builder.data
            }
            try workspace.write(contents, to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        let assets = GameAssets(files: files)
        var replay = AASReplay(files: files) { path in try assets.map(at: path) }
        for step in trace.steps where !["force", "loose", "pak", "mount"].contains(step.verb) {
            let rows = try replay.run(step)
            #expect(rows == step.rows, "\(step)")
            if rows != step.rows { return }
        }
    }

    @Test(
        "Retail maps load and answer as id's code does",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable),
        arguments: Self.comparedMaps())
    func retailMap(_ name: String) throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-aas.tsv", besideTestFile: #filePath)
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let assets = GameAssets(files: files)
        var replay = AASReplay(files: files) { path in try assets.map(at: path) }
        var isInMap = false
        for line in summary {
            let fields = ReferenceTrace.fields(of: line)
            guard let (step, expected) = Self.step(fields) else { continue }
            // Each map has a system of its own, from its load to its shutdown; library variables are for all.
            if step.verb == "loadmap" { isInMap = step.field(0) == "maps/\(name).bsp" }
            guard isInMap || step.verb == "botvar" else { continue }
            let rows = try replay.run(step)
            let found =
                step.verb == "loadmap" ? rows.filter { $0.first == "map" }.flatMap(\.self) : Self.digest(of: rows)
            #expect(found == expected, "\(step)")
        }
    }

    /// Returns the retail maps a run compares: one without optimisation, all three in a release build.
    ///
    /// - Returns: The maps' names.
    static func comparedMaps() -> [String] {
        #if DEBUG
            ["q3dm1"]
        #else
            ["q3dm1", "q3dm17", "q3tourney2"]
        #endif
    }

    /// Returns the step a summary row names, and what the row keeps of the step's rows.
    ///
    /// A map's load keeps its `map` row whole; every other step keeps a digest of its rows (``digest(of:)``).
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

    /// Returns the digest the summary keeps of a step's rows, without what was printed (`digest_row`,
    /// `without_messages`, `Reference/idcapture.py`).
    ///
    /// - Parameter rows: The rows.
    /// - Returns: `1`, the size in bytes of the rows' lines, each followed by a line feed, and their CRC-32.
    static func digest(of rows: [[String]]) -> [String] {
        let text = rows.filter { $0.first != "print" }.flatMap { (ReferenceTrace.line(of: $0) + "\n").gameBytes }
        var checksum = CRC32()
        checksum.update(with: text)
        return ["1", String(text.count), checksum.value.eightHexadecimalDigits]
    }

    /// Returns the bytes a script's content stands for.
    ///
    /// - Parameter field: `=` and the text, or `*`, a count, a space and a text to repeat.
    /// - Returns: The bytes.
    private static func contents(_ field: String) -> [UInt8] {
        let text = String(field.dropFirst())
        guard field.hasPrefix("*") else { return text.gameBytes }
        let parts = text.split(separator: " ", maxSplits: 1)
        return String(repeating: String(parts[1]), count: Int(parts[0]) ?? 0).gameBytes
    }
}
