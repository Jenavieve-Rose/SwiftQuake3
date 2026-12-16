// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Metal
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// What the world renderer keeps between frames and between maps (A10.1, A10.2).
@Suite(
    "World lifetime", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct WorldLifetimeTests {
    /// Returns the bytes the process's malloc zones have handed out and not had back.
    ///
    /// - Returns: The bytes in use.
    static func heapInUse() -> Int {
        var statistics = malloc_statistics_t()
        unsafe malloc_zone_statistics(nil, &statistics)
        return statistics.size_in_use
    }

    /// Draws one frame from the first spawn point of `q3dm1` with a dynamic light, as a game frame would.
    ///
    /// - Parameter probe: The probe whose scene draws.
    /// - Throws: An error the renderer kept from the frame.
    static func drawLitFrame(_ probe: WorldViewProbe) throws {
        probe.scene.beginFrame(stereoFrame: 0)
        probe.scene.clearScene()
        probe.scene.addLight(at: Vector3(320, 1328, 0), intensity: 200, colour: Vector3(1, 0, 0), isAdditive: false)
        probe.scene.renderScene(WorldDrawingTests.view(over: SIMD4(0, 0, 640, 480)))
        probe.scene.endFrame()
        if let error = probe.scene.takeError() { throw error }
        try probe.scene.renderer.waitUntilIdle()
    }

    /// Returns where the per-frame lists keep their elements: the view's draw surfaces and culling candidates,
    /// and the encoder's resolved passes.
    ///
    /// - Parameter scene: The renderer.
    /// - Returns: The three lists' buffer addresses.
    static func listStorage(of scene: MetalSceneRenderer) -> [UInt] {
        [
            Self.storage(of: scene.frontEnd.drawSurfaces), Self.storage(of: scene.frontEnd.candidates),
            Self.storage(of: scene.encoder.resolved),
        ]
    }

    /// Returns the address of an array's buffer.
    ///
    /// - Parameter array: The array.
    /// - Returns: Its first element's address, or 0 without a buffer.
    static func storage<Element>(of array: [Element]) -> UInt {
        array.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
    }

    @Test(
        "After warm-up, frames of q3dm1 with a dynamic light keep their lists' storage and leave the heap where it was",
        arguments: [false, true])
    func heapStaysFlat(isParallel: Bool) throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        probe.scene.worldSettings.isParallel = isParallel
        for _ in 0..<30 { try Self.drawLitFrame(probe) }
        let storage = Self.listStorage(of: probe.scene)
        #expect(!storage.contains(0))
        // The heap is the whole process's, and other tests allocate while this runs, so the frames are measured
        // in rounds and the quietest must be flat. Before each frame drained its autorelease pool, Metal's
        // autoreleased objects grew every round, by 0.5 KB a frame serially and 1.5 KB in parallel: at least 25 KB a
        // round. Under the Xcode scheme, where more suites run at once, the quietest of 8 rounds once still grew by
        // 12 KB of other tests' allocations, so there are 16 rounds and the limit is 16 KB.
        var rounds: [Int] = []
        for _ in 0..<16 {
            let before = Self.heapInUse()
            for _ in 0..<50 { try Self.drawLitFrame(probe) }
            rounds.append(Self.heapInUse() - before)
        }
        #expect(
            Self.listStorage(of: probe.scene) == storage,
            "a per-frame list was made anew: \(storage) then \(Self.listStorage(of: probe.scene))")
        #expect((rounds.min() ?? .max) < 16 * 1_024, "the heap grew by \(rounds) bytes in each round")
    }

    @Test("A map change lets go of the old world's lightmaps and draws the new one")
    func mapChangeReleasesWorld() throws {
        let probe = try WorldViewProbe(width: 64, height: 48)
        let scene = probe.scene
        let handles = try #require(scene.materials?.lightmaps)
        #expect(!handles.isEmpty)
        // The lightmaps' atlas page, which only the cache holds.
        weak let page = scene.cache[handles[0]]
        #expect(page != nil)
        // The client's map change: RE_Shutdown( 0 ), then a new registration and world (CL_InitRenderer).
        scene.shutdown(destroyingWindow: false)
        #expect(scene.world == nil && scene.cache.textures.isEmpty)
        #expect(page == nil)
        _ = scene.beginRegistration()
        try scene.loadWorld("maps/q3dm17.bsp")
        let world = try #require(scene.world)
        #expect(world.name == "maps/q3dm17.bsp")
        scene.endRegistration()
        let lightmaps = try #require(scene.materials?.lightmaps)
        #expect(!lightmaps.isEmpty && lightmaps.allSatisfy { scene.cache[$0] != nil })
        // The first of retail-world.tsv's views of q3dm17.
        let view = WorldViewCapture.View(
            name: "q3dm17", origin: Vector3(-208, 776, 368), angles: Vector3(-30, 0, 0), pixels: [])
        let pixels = try probe.draw(view, fieldOfView: SIMD2(90, 73.739792), time: 1_000)
        let lit = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0] > 16 || pixels[$0 + 1] > 16 }
        #expect(lit.count > pixels.count / 4 / 10, "the view draws the new map")
        #expect(scene.takeError() == nil)
    }
}
