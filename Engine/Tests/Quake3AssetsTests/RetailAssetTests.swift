// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests that decode everything in id's nine archives (T3.7 and T3.8).
///
/// Nothing from the game's files is pinned: `retail-assets.tsv` has only counts, sizes and checksums of what
/// id's own decoders made of them. When one differs, compare with the whole trace, which `Scripts/parity.sh`
/// leaves in `Reference/captures/retail-assets.txt`.
@Suite("Retail assets", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable), .serialized)
struct RetailAssetTests {
    /// The folder that holds the test's links.
    private let workspace: TemporaryWorkspace

    /// The decoders over id's archives.
    private let assets: GameAssets

    /// The names of all files in the archives, in lower case and in byte order.
    private let names: [String]

    /// Mounts id's archives.
    ///
    /// - Throws: The file system's error when an archive can't be read.
    init() throws {
        workspace = try TemporaryWorkspace()
        assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        let archives = try BaseGame.idArchiveNames.map { name in
            try ZipArchive(at: try #require(RetailData.archive(named: name)), name: name)
        }
        names = Set(archives.flatMap(\.entries).filter { $0.size > 0 }.map(\.name.lowercasedASCII)).sorted()
    }

    /// Returns the files with one of some endings.
    ///
    /// - Parameter endings: The endings, dots included.
    /// - Returns: The paths in byte order.
    private func paths(_ endings: String...) -> [String] {
        names.filter { name in endings.contains { name.hasSuffix($0) } }
    }

    /// Returns a row of `retail-assets.tsv` for some blocks of a trace.
    ///
    /// - Parameters:
    ///   - kind: What the blocks are about.
    ///   - blocks: The blocks' lines, without line breaks.
    /// - Returns: The kind, the number of blocks, their size and their CRC-32.
    private func digest(_ kind: String, _ blocks: [[String]]) -> String {
        let bytes = blocks.flatMap { lines in lines.flatMap { Array($0.utf8) + [UInt8(ascii: "\n")] } }
        var checksum = CRC32()
        checksum.update(with: bytes)
        return "\(kind)\t\(blocks.count)\t\(bytes.count)\t\(checksum.value.eightHexadecimalDigits)"
    }

    /// Returns the row that id's decoders gave for a kind of asset.
    ///
    /// - Parameter kind: The kind.
    /// - Returns: The row.
    /// - Throws: An expectation's error when there is none.
    private func expectedDigest(_ kind: String) throws -> String {
        let rows = try ReferenceTrace.lines(ofFixture: "retail-assets.tsv")
        return String(try #require(rows.first { $0.hasPrefix("\(kind)\t") }))
    }

    /// A Boolean value that indicates whether the tests are compiled with optimisation.
    private static let isOptimised: Bool = {
        #if DEBUG
            false
        #else
            true
        #endif
    }()

    @Test(
        "Every image, model, skin and sound is what id's decoders make of it",
        .enabled(if: isOptimised, "Takes minutes without optimisation: Scripts/verify.sh runs it in a release build"),
        arguments: [("image", [".jpg", ".tga"]), ("model", [".md3"]), ("skin", [".skin"]), ("sound", [".wav"])])
    func matchesReference(kind: String, endings: [String]) async throws {
        let paths = names.filter { name in endings.contains { name.hasSuffix($0) } }
        let assets = assets
        let blocks = try await withThrowingTaskGroup(of: (Int, [String]).self) { group in
            for (index, path) in paths.enumerated() {
                group.addTask {
                    let step = try #require(ReferenceTrace(lines: ["> \(kind)\t\(path)"]).steps.first)
                    var replay = AssetReplay(assets: assets)
                    let rows = try replay.run(step).filter { $0[0] != "print" }
                    return (index, ["\(kind)\t\(path)"] + rows.map(ReferenceTrace.line))
                }
            }
            return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        let ordered = blocks.sorted { $0.key < $1.key }.map(\.value)
        #expect(digest(kind, ordered) == (try expectedDigest(kind)))
    }

    @Test("Every material is what id's parser makes of it, with the same warnings in the same order")
    func materials() throws {
        #expect(paths(".shader").count == 30)
        let library = try assets.materials()
        var definitions: [[String]] = []
        var warnings: [[String]] = []
        for name in library.names {
            let rows = try #require(library.definition(named: name)).traceRows
            definitions.append([name] + rows.filter { $0[0] != "print" }.map(ReferenceTrace.line))
            warnings += rows.filter { $0[0] == "print" }.map { [ReferenceTrace.line(of: $0)] }
        }
        #expect(digest("material", definitions) == (try expectedDigest("material")))
        #expect(digest("warning", warnings) == (try expectedDigest("warning")))
    }

    @Test("Every map decodes, and q3dm1 has the numbers of the design doc")
    func maps() throws {
        let maps = paths(".bsp")
        #expect(maps.count == 36)
        for path in maps {
            let map = try assets.map(at: path)
            #expect(map.entities.first?["classname"] == "worldspawn", "\(path)")
            #expect(map.lightGrid != nil || map.lightmaps.isEmpty, "\(path)")
        }
        let map = try assets.map(at: "maps/q3dm1.bsp")
        #expect(map.surfaces.count == 2097)
        #expect(map.surfaces.count { $0.kind == .planar } == 1942)
        #expect(map.surfaces.count { if case .patch = $0.kind { true } else { false } } == 113)
        #expect(map.surfaces.count { $0.kind == .triangleSoup } == 42)
        #expect(map.leafs.count == 2109)
        #expect(map.brushes.count == 987)
        #expect(map.vertices.count == 13978)
        #expect(map.lightmaps.count == 9)
        #expect(map.entities.count == 161)
    }

    /// Loads maps, images, models and sounds, and returns them with the time it took.
    ///
    /// - Parameters:
    ///   - isParallel: The value of `com_parallel`.
    ///   - step: Which assets to take: each of them for 1, every tenth for 10.
    /// - Returns: The assets and the time.
    /// - Throws: The loader's error.
    private func scan(isParallel: Bool, every step: Int) async throws -> (assets: Scan, time: Duration) {
        let sample = { (paths: [String]) in stride(from: 0, to: paths.count, by: step).map { paths[$0] } }
        let loader = AssetLoader(assets: assets, isParallel: isParallel)
        let clock = ContinuousClock()
        let start = clock.now
        var maps: [LoadedMap] = []
        for path in sample(paths(".bsp")).prefix(step == 1 ? 36 : 1) { maps.append(try await loader.map(at: path)) }
        let scan = Scan(
            maps: maps, images: try await loader.images(at: sample(paths(".jpg", ".tga"))),
            models: try await loader.models(at: sample(paths(".md3"))),
            sounds: try await loader.sounds(at: sample(paths(".wav"))))
        return (scan, clock.now - start)
    }

    /// Everything one scan of the archives loaded.
    private struct Scan: Equatable, Sendable {
        /// The maps, each with what it names.
        let maps: [LoadedMap]

        /// The images.
        let images: [LoadedAsset<ImageData>]

        /// The models.
        let models: [LoadedAsset<ModelLevels>]

        /// The sounds.
        let sounds: [LoadedAsset<SoundSample>]
    }

    @Test("com_parallel 0 and 1 load the same")
    func parallelIsIdentical() async throws {
        // Without optimisation everything takes minutes, so those runs take a sample.
        let step = Self.isOptimised ? 1 : 40
        let serial = try await scan(isParallel: false, every: step)
        let parallel = try await scan(isParallel: true, every: step)
        #expect(serial.assets == parallel.assets)
        #expect(serial.assets.images.allSatisfy { $0.value != nil })
        print("Retail load, every \(step): com_parallel 0 took \(serial.time), com_parallel 1 took \(parallel.time)")
    }
}
