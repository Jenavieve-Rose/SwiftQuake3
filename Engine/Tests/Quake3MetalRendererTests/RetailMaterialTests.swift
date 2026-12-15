// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3MetalRenderer
import Quake3TestSupport
import Testing

/// Finishes every retail material, and an implicit material for every retail image, as id's `tr_shader.c` did
/// (T9.3 with retail data).
///
/// Nothing from the game's files is pinned: `retail-materials.tsv` has the number, size and CRC-32 of the names,
/// then for each pass of cvars those of the rows id wrote for every find. When one differs, compare with the whole
/// trace, which `Scripts/parity.sh` leaves in `Reference/captures/retail-materials.txt`. The passes and steps are
/// those of `retail_material_steps` in `Reference/idcapture.py`.
@Suite("Retail materials", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailMaterialTests {
    /// The cvars each pass forces, by the pass's name.
    private static let passes: KeyValuePairs<String, [(String, String)]> = [
        "material": [], "material-vertex": [("r_vertexLight", "1")],
        "material-fast": [("r_ignoreFastPath", "0"), ("r_detailtextures", "0")],
    ]

    /// The cvars' defaults, which each pass's cvars go back to after it.
    private static let defaults = ["r_vertexLight": "0", "r_ignoreFastPath": "1", "r_detailtextures": "1"]

    /// The lightmaps each name is found for: the first, none, vertex light, the white image and the screen.
    private static let lightmaps = ["0", "-1", "-3", "-2", "-4"]

    /// The number of different pipelines the retail materials need under all three passes' cvars.
    private static let retailPipelineCount = 23

    /// The names found between restarts of the material list.
    private static let namesPerList = 400

    /// A Boolean value that indicates whether the tests are compiled with optimisation.
    private static let isOptimised: Bool = {
        #if DEBUG
            false
        #else
            true
        #endif
    }()

    @Test(
        "Every retail material and image finishes as id's did, under each pass's cvars",
        .enabled(if: isOptimised, "Takes minutes without optimisation: Scripts/verify.sh runs it in a release build"))
    func matchesReference() throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        let archives = try BaseGame.idArchiveNames.map { name in
            try ZipArchive(at: try #require(RetailData.archive(named: name)), name: name)
        }
        let images = archives.flatMap(\.entries).filter { $0.size > 0 }.map(\.name.lowercasedASCII)
            .filter { $0.hasSuffix(".tga") || $0.hasSuffix(".jpg") }
        let implicit = images.map { String($0.prefix { $0 != "." }) }
        let names = Set(try assets.materials().names + implicit).sorted()
        let expected = try ReferenceTrace.lines(ofFixture: "retail-materials.tsv")
        #expect(
            Substring(Self.digestRow("names", count: names.count, bytes: names.flatMap { $0.gameBytes + [10] }))
                == expected[0])
        var replay = MaterialReplay(assets: assets)
        var keys: Set<PipelineKey> = []
        for (index, (kind, settings)) in Self.passes.enumerated() {
            var lines = settings.map { "> force\t\($0.0)\t\($0.1)" }
            for start in stride(from: 0, to: names.count, by: Self.namesPerList) {
                lines.append("> initshaders\t1")
                for name in names[start..<min(start + Self.namesPerList, names.count)] {
                    lines += Self.lightmaps.map { "> findshader\t\(name)\t\($0)\t1" }
                }
            }
            lines += settings.compactMap { setting in Self.defaults[setting.0].map { "> force\t\(setting.0)\t\($0)" } }
            var bytes: [UInt8] = []
            var count = 0
            for step in ReferenceTrace(lines: lines.map { Substring($0) }).steps {
                if step.verb == "initshaders" { keys.formUnion(replay.registry?.pipelineKeys ?? []) }
                let rows = try replay.run(step)
                guard step.verb == "findshader" else { continue }
                count += 1
                for line in [ReferenceTrace.line(of: [step.verb] + step.fields)] + rows.map(ReferenceTrace.line) {
                    bytes += Array(line.utf8) + [UInt8(ascii: "\n")]
                }
            }
            #expect(Substring(Self.digestRow(kind, count: count, bytes: bytes)) == expected[index + 1])
        }
        keys.formUnion(replay.registry?.pipelineKeys ?? [])
        #expect(keys.count == Self.retailPipelineCount)
        if let device = GPUSupport.device {
            let surface = try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1))
            let pipelines = try MaterialPipelines(renderer: try MetalRenderer(device: device, surface: surface))
            try pipelines.prepare(keys)
            #expect(pipelines.count == keys.count)
        }
    }

    /// Returns a summary row as `digest_row` in `Reference/idcapture.py` writes it.
    ///
    /// - Parameters:
    ///   - kind: The row's name.
    ///   - count: The number of blocks.
    ///   - bytes: All the blocks.
    /// - Returns: The kind, the count, the size and the CRC-32, separated by tabs.
    private static func digestRow(_ kind: String, count: Int, bytes: [UInt8]) -> String {
        var checksum = CRC32()
        checksum.update(with: bytes)
        return "\(kind)\t\(count)\t\(bytes.count)\t\(checksum.value.eightHexadecimalDigits)"
    }
}
