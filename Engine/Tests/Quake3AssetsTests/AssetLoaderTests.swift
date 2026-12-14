// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests of the loader's tasks over files made by hand (T3.8, audit A3.4).
@Suite("Asset loader")
struct AssetLoaderTests {
    /// The folder that holds the game's files.
    private let workspace: TemporaryWorkspace

    /// The decoders over those files.
    private let assets: GameAssets

    /// Makes a game of one map, with a material, images, a model and a sound.
    ///
    /// - Throws: The file system's error when a file can't be made.
    init() throws {
        workspace = try TemporaryWorkspace()
        var files = ["default.cfg": Data("unbindall\n".utf8), "maps/room.bsp": Data(BSPBuilder().contents)]
        files["scripts/room.shader"] = Data(
            "test/wall\n{\n{\nmap textures/a.tga\n}\n{\nanimMap 1 textures/b.tga textures/a.tga\n}\n}\n".utf8)
        for (name, shade) in [("textures/a", 1), ("textures/b", 2), ("test/flare", 3)] as [(String, UInt8)] {
            var image = ByteBuilder()
            image.append(bytes: [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 24, 0, shade, shade, shade])
            files["\(name).tga"] = image.data
        }
        files["models/lamp.md3"] = Data("IDP3 but nothing more".utf8)
        for (path, contents) in files { try workspace.write(contents, to: "data/baseq3/\(path)") }
        assets = GameAssets(
            files: try GameFileSystem(
                folders: GameFolders(
                    data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))))
    }

    @Test("A map loads with everything it names, and the same with and without tasks")
    func map() async throws {
        let serial = try await AssetLoader(assets: assets, isParallel: false).map(at: "maps/room.bsp")
        #expect(serial.images.map(\.path) == ["textures/a.tga", "textures/b.tga", "test/fog.tga", "test/flare.tga"])
        #expect(serial.images.map { $0.value?.pixels.first } == [1, 2, nil, 3])
        #expect(serial.models.map(\.path) == ["models/lamp.md3"])
        #expect(serial.models.first?.warnings.count == 1)
        #expect(serial.sounds.map(\.path) == ["sound/hum.wav"])
        #expect(serial.materials.names == ["test/wall"])
        for taskCount in [1, 2, 16] {
            let parallel = AssetLoader(assets: assets, maximumTaskCount: taskCount)
            #expect(try await parallel.map(at: "maps/room.bsp") == serial)
        }
    }

    @Test("Results keep the order of the paths, repeats and missing files included", arguments: [false, true])
    func order(isParallel: Bool) async throws {
        let paths = (0..<100).map { ["textures/a.tga", "textures/none.tga", "textures/b.tga"][$0 % 3] }
        let images = try await AssetLoader(assets: assets, isParallel: isParallel).images(at: paths)
        #expect(images.map(\.path) == paths)
        #expect(images.map { $0.value?.pixels.first } == (0..<100).map { [1, nil, 2][$0 % 3] })
    }

    @Test("A missing or damaged map is an error that ends the level, not the game", arguments: [false, true])
    func badMap(isParallel: Bool) async throws {
        try workspace.write(Data("IBSP".utf8), to: "data/baseq3/maps/bad.bsp")
        let loader = AssetLoader(assets: assets, isParallel: isParallel)
        let missing = await #expect(throws: EngineError.self) { try await loader.map(at: "maps/none.bsp") }
        #expect(missing == .drop("Couldn't load maps/none.bsp"))
        let damaged = await #expect(throws: EngineError.self) { try await loader.map(at: "maps/bad.bsp") }
        #expect(damaged.map { "\($0)".contains("maps/bad.bsp") } == true)
    }

    @Test("A cancelled load stops instead of giving a result", arguments: [false, true])
    func cancellation(isParallel: Bool) async {
        let loader = AssetLoader(assets: assets, isParallel: isParallel)
        let loads: [@Sendable () async throws -> Void] = [
            { _ = try await loader.images(at: ["textures/a.tga"]) }, { _ = try await loader.map(at: "maps/room.bsp") },
        ]
        for load in loads {
            let task = Task {
                while !Task.isCancelled { await Task.yield() }
                try await load()
            }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }
}
