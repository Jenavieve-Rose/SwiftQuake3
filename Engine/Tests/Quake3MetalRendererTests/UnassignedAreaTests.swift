// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Draws `q3tourney4` from inside leaf 438, one of its two leaves with a cluster but area -1, and checks the
/// leaf is marked visible whatever the area mask says.
///
/// id's `R_MarkLeaves` (`tr_world.c`) tests `areamask[leaf->area >> 3]`, which for area -1 reads the byte
/// before the mask: the top byte of `trRefdef_t.rdflags` on id's little-endian machines, whose bit 7 (the
/// flags' sign bit) is never set. So id always draws such a leaf; the port read index -1 and trapped, which
/// crashed the game on that map.
@Suite("Leaves without an area", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct UnassignedAreaTests {
    @Test("A leaf in area -1 is visible with every area closed", arguments: [false, true])
    func leafWithoutAreaIsVisible(isParallel: Bool) throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        var replay = WorldReplay(assets: assets, isParallel: isParallel)
        let closed = String(repeating: "ff", count: 32)
        let steps = [
            "initshaders\t0", "worldinit\t1", "loadworld\tmaps/q3tourney4.bsp", "newframe",
            "renderview\t385\t-48\t520\t0\t0\t0\t90\t73.74\t640\t480\t0\t\(closed)",
        ]
        var rows: [[String]] = []
        for line in steps {
            let step = try #require(ReferenceTrace(lines: ["> " + line[...]]).steps.first)
            rows = try replay.run(step)
        }
        let head = try #require(rows.first { $0.first == "viewparms" })
        #expect(head.last?.hasPrefix("0 213 ") == true)
        let leaves = try #require(rows.first { $0.first == "leaves" })
        #expect(leaves.last?.split(separator: " ").contains("438") == true)
    }
}
