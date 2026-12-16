// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Loads three retail maps with the port's renderer, draws 50 views of each, 20 more with retail models in them,
/// samples each light grid at 1,000 points and makes 500 seeded marks between them, and compares every step's
/// digest with id's (T10.2, T10.4, T11.1, T11.2).
///
/// The marks are made as `CG_ImpactMark` makes them, on the maps' faces and curves: most as weapons leave them,
/// some large or with small limits so id's limits of 64 surfaces, points and fragments are reached, and some
/// in the air.
/// The views stand at the maps' entities and look about them; each digest covers the view's cluster, far plane,
/// visible box, visible leaves and sorted draw surfaces. The model views add players, weapons and items near and
/// far, each followed by its blended points, and the tags of three player models. The summary, `retail-world.tsv`, holds the steps and id's
/// digests; the traces themselves come from the game's files and are never committed. The replay runs with
/// `com_parallel` 0 and 1, which must both give id's digests (T10.7).
@Suite("Retail world", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailWorldTests {
    /// Returns a step's summary row: the step, then the number, size and CRC-32 of its rows without printed
    /// lines, as `idcapture.digest_row` writes it.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - rows: The rows the port made for it.
    /// - Returns: The row.
    private static func summary(of step: ReferenceTrace.Step, rows: [[String]]) -> String {
        var checksum = CRC32()
        var size = 0
        for row in rows where row.first != "print" && row.first != "error" {
            let bytes = Array(ReferenceTrace.line(of: row).utf8) + [UInt8(ascii: "\n")]
            checksum.update(with: bytes)
            size += bytes.count
        }
        return ([step.verb] + step.fields).joined(separator: "\t")
            + "\t1\t\(size)\t\(checksum.value.eightHexadecimalDigits)"
    }

    @Test(
        "Three maps load, draw 210 views with models, light 3,000 points and take 500 marks as id's renderer does",
        arguments: [false, true])
    func matchesReference(isParallel: Bool) throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        var replay = WorldReplay(assets: assets, isParallel: isParallel)
        var views = 0
        var marks = 0
        for line in try ReferenceTrace.lines(ofFixture: "retail-world.tsv") {
            // A digest is the last three fields of a row.
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).dropLast(3)
            let step = try #require(ReferenceTrace(lines: ["> " + fields.joined(separator: "\t")[...]]).steps.first)
            let rows = try replay.run(step)
            if step.verb == "renderview" { views += 1 }
            if step.verb == "markfragments" { marks += 1 }
            #expect(Self.summary(of: step, rows: rows) == String(line))
        }
        #expect(views == 210)
        #expect(marks == 500)
    }
}
