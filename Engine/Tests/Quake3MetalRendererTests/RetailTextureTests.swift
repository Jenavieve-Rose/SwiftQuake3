// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Makes a texture of every image in id's nine archives, as id's `tr_image.c` did (T9.2 with retail data).
///
/// Nothing from the game's files is pinned: `retail-textures.tsv` has, for each pass of settings, the number of
/// images and the size and CRC-32 of what id gave OpenGL for them. When one differs, compare with the whole trace,
/// which `Scripts/parity.sh` leaves in `Reference/captures/retail-textures.txt`. The passes and steps are those
/// of `retail_texture_steps` in `Reference/idcapture.py`.
@Suite("Retail textures", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailTextureTests {
    /// The settings each pass forces, by the pass's name.
    private static let passes: KeyValuePairs<String, [(String, String)]> = [
        "texture": [], "texture-smooth": [("r_picmip", "0"), ("r_simpleMipMaps", "0")],
    ]

    /// The textures made between restarts of the image list.
    private static let texturesPerList = 1_000

    /// A Boolean value that indicates whether the tests are compiled with optimisation.
    private static let isOptimised: Bool = {
        #if DEBUG
            false
        #else
            true
        #endif
    }()

    @Test(
        "Every retail image makes the levels id made, under each pass's settings",
        .enabled(if: isOptimised, "Takes minutes without optimisation: Scripts/verify.sh runs it in a release build"))
    func matchesReference() throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        let archives = try BaseGame.idArchiveNames.map { name in
            try ZipArchive(at: try #require(RetailData.archive(named: name)), name: name)
        }
        let names = Set(
            archives.flatMap(\.entries).filter { $0.size > 0 }.map(\.name.lowercasedASCII)
                .filter { $0.hasSuffix(".tga") || $0.hasSuffix(".jpg") }
        ).sorted()
        var replay = TextureReplay(assets: assets)
        let expected = try ReferenceTrace.lines(ofFixture: "retail-textures.tsv")
        for (index, (kind, settings)) in Self.passes.enumerated() {
            var lines = settings.map { "> force\t\($0.0)\t\($0.1)" } + ["> glconfig\t1\t32\t16384\t1"]
            for start in stride(from: 0, to: names.count, by: Self.texturesPerList) {
                lines.append("> initimages")
                let list = names[start..<min(start + Self.texturesPerList, names.count)]
                lines += list.map { "> find\t\($0)\t1\t1\trepeat" }
            }
            var bytes: [UInt8] = []
            var count = 0
            for step in ReferenceTrace(lines: lines.map { Substring($0) }).steps {
                let rows = try replay.run(step)
                guard step.verb == "find" else { continue }
                count += 1
                let kept = rows.filter { $0[0] != "print" }.map { $0[0] == "error" ? ["error"] : $0 }
                for line in [ReferenceTrace.line(of: [step.verb] + step.fields)] + kept.map(ReferenceTrace.line) {
                    bytes += Array(line.utf8) + [UInt8(ascii: "\n")]
                }
            }
            var checksum = CRC32()
            checksum.update(with: bytes)
            let row = "\(kind)\t\(count)\t\(bytes.count)\t\(checksum.value.eightHexadecimalDigits)"
            #expect(Substring(row) == expected[index])
        }
    }
}
