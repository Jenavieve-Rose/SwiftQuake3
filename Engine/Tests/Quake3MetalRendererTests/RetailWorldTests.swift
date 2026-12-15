// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Loads three retail maps with the port's renderer, draws 50 views of each and samples each light grid at 1,000
/// points, and compares every step's digest with id's (T10.2, T10.4).
///
/// The views stand at the maps' entities and look about them; each digest covers the view's cluster, far plane,
/// visible box, visible leaves and sorted draw surfaces. The summary, `retail-world.tsv`, holds the steps and id's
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
        "Three maps load, draw 150 views and light 3,000 points as id's renderer does",
        arguments: [false, true])
    func matchesReference(isParallel: Bool) throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        var replay = WorldReplay(assets: assets, isParallel: isParallel)
        var views = 0
        for line in try ReferenceTrace.lines(ofFixture: "retail-world.tsv") {
            // A digest is the last three fields of a row.
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).dropLast(3)
            let step = try #require(ReferenceTrace(lines: ["> " + fields.joined(separator: "\t")[...]]).steps.first)
            let rows = try replay.run(step)
            if step.verb == "renderview" { views += 1 }
            #expect(Self.summary(of: step, rows: rows) == String(line))
        }
        #expect(views == 150)
    }
}
