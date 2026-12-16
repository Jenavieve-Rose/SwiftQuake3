// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The renderer's parallel stages give what their serial forms give (chunk 10.8, T10.7, D-11).
///
/// The draw lists of T10.2 and T10.3 are compared with id's under both settings by ``RetailWorldTests`` and
/// ``WorldTraceTests``; these tests compare the two settings directly for what has no id trace: the light grid
/// sampled in batches, and the frame the GPU draws when the last render pass is split over encoding lanes.
@Suite(
    "Parallel rendering", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct ParallelRenderingTests {
    @Test("1,000 seeded points of q3dm1's light grid light the same in parallel, serially and one by one")
    func lightGridSamples() throws {
        let probe = try WorldViewProbe(width: 64, height: 48)
        let world = try #require(probe.scene.world)
        let grid = try #require(world.lightGrid)
        var random = SeededGenerator(seed: 10_4)
        let bounds = world.submodels[0].bounds
        let points = (0..<1_000).map { _ in
            Vector3(
                Float.random(in: bounds.minimum.x...bounds.maximum.x, using: &random),
                Float.random(in: bounds.minimum.y...bounds.maximum.y, using: &random),
                Float.random(in: bounds.minimum.z...bounds.maximum.z, using: &random))
        }
        let parallel = EntityLighting.sample(grid, at: points, ambientScale: 0.6, directedScale: 1, isParallel: true)
        let serial = EntityLighting.sample(grid, at: points, ambientScale: 0.6, directedScale: 1, isParallel: false)
        #expect(parallel == serial)
        #expect(serial == points.map { EntityLighting.sample(grid, at: $0, ambientScale: 0.6, directedScale: 1) })
    }

    @Test("Four of q3dm1's named views draw the same pixels with com_parallel 0 and 1, long passes split in lanes")
    func splitPassMatches() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let places: [(String, Vector3, Vector3)] = [
            ("intermission", Vector3(668, 2304, 128), Vector3(10, 270, 0)),
            ("spawn-1", Vector3(216, 1328, 50), Vector3(5, 0, 0)),
            ("spawn-3", Vector3(1052, 1432, 50), Vector3(5, 135, 0)),
            ("spawn-5", Vector3(1024, 1000, 50), Vector3(5, 90, 0)),
        ]
        var splitViews = 0
        for (name, origin, angles) in places {
            let view = WorldViewCapture.View(name: name, origin: origin, angles: angles, pixels: [])
            probe.scene.worldSettings.isParallel = false
            let serial = try probe.draw(view, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
            let passes = try #require(probe.scene.planner?.frame.draws.count)
            if passes >= 2 * FrameEncoder.passesPerLane { splitViews += 1 }
            probe.scene.worldSettings.isParallel = true
            let parallel = try probe.draw(view, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
            #expect(serial == parallel, "\(view.name)")
        }
        // A view with few passes stays in one piece; most of these are long enough to split.
        #expect(splitViews >= 3)
    }
}
