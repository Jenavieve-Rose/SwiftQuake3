// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Client
import Quake3FileSystem
import Quake3Host
import Quake3Networking
import Quake3TestSupport
import Synchronization
import Testing

@testable import Quake3MetalRenderer

/// Audit A13.2: every way the engine restarts a part of itself lets go of what that part made.
///
/// One session on q3dm1 draws through a real ``MetalSceneRenderer``. After each restart (`vid_restart`, a resize
/// through `vid_restart`, `snd_restart`, a new map, a disconnect and a reconnect, and a dropped game) the session
/// plays a few frames, and the renderer must hold exactly the textures it held after the first load, with no
/// texture still waiting to be retired. A restart that left something behind would add to the count each time.
@Suite(
    "A13.2: restarts release what they made", .tags(.retailData, .gpu),
    .enabled(if: RetailData.isAvailable && HostGPU.device != nil, "Needs retail data and a Metal 4 GPU"))
@ClientActor
struct RestartTests {
    @Test("vid_restart, a resize, snd_restart, map changes, a disconnect and a drop leave the renderer as it was")
    func restartsRelease() async throws {
        let device = try #require(HostGPU.device)
        let sizeRequest = SurfaceSizeRequest()
        let made = MadeScene()
        let session = try await HostSession.start(commandLine: "+set g_doWarmup 0 +map q3dm1") { files in
            let surface = try OffscreenSurface(device: device, size: PixelSize(width: 320, height: 240))
            let scene = try MetalSceneRenderer(
                renderer: try MetalRenderer(device: device, surface: surface), assets: GameAssets(files: files),
                milliseconds: { 0 })
            scene.sizeRequest = sizeRequest
            made.scene = scene
            return scene
        }
        let scene = try #require(made.scene)
        try #require(await session.run(until: { $0.client.state == .active }, frames: 600))
        await session.run(frames: 10)
        let loaded = Self.footprint(of: scene)
        #expect(loaded.textures > 100)

        let restarts: [(name: String, lines: [String])] = [
            ("vid_restart", ["vid_restart"]),
            ("vid_restart twice", ["vid_restart", "vid_restart"]),
            ("snd_restart", ["snd_restart"]),
            ("map q3dm1 again", ["map q3dm1"]),
            ("disconnect, then map q3dm1", ["disconnect", "map q3dm1"]),
            ("a dropped game, then map q3dm1", ["error drop", "map q3dm1"]),
        ]
        for restart in restarts {
            for line in restart.lines {
                session.post(.consoleLine(line))
                await session.run(frames: 3)
            }
            try #require(
                await session.run(until: { $0.client.state == .active }, frames: 600), "\(restart.name) never played")
            await session.run(frames: 10)
            #expect(Self.footprint(of: scene) == loaded, "\(restart.name)")
        }

        sizeRequest.size.withLock { $0 = PixelSize(width: 400, height: 300) }
        session.post(.consoleLine("vid_restart"))
        await session.run(frames: 13)
        #expect(scene.renderer.targets.size == PixelSize(width: 400, height: 300))
        #expect(Self.footprint(of: scene) == loaded, "a resize")
        #expect(session.host.client.state == .active)
        await session.host.shutDown()
    }

    /// The renderer the session made, kept for the test to look into.
    final class MadeScene {
        /// The renderer, once the session made it.
        var scene: MetalSceneRenderer?
    }

    /// The renderer's holdings that a restart must give back.
    struct Footprint: Equatable {
        /// The textures the cache holds.
        var textures: Int

        /// The textures released but not yet retired, which the GPU might still read.
        var retired: Int

        /// The models registered.
        var models: Int
    }

    /// Returns what a renderer holds now.
    ///
    /// - Parameter scene: The renderer.
    /// - Returns: Its texture, retired-texture and model counts.
    static func footprint(of scene: MetalSceneRenderer) -> Footprint {
        Footprint(
            textures: scene.cache.textures.count { $0 != nil }, retired: scene.cache.retired.count,
            models: scene.models.count)
    }
}
