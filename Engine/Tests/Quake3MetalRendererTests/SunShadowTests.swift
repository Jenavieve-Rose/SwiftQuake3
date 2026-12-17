// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// The sun's shadow maps on `q3ctf3`, whose sky has `q3map_sun` and whose bases have fog (14F.3, doc D-21).
///
/// Under `r_fog 2` the static map is drawn when the map loads, and the map of moving things each frame; both are
/// read back and checked against the casters' own depths, under Metal validation.
@Suite(
    "Sun shadow maps", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct SunShadowTests {
    /// The map.
    static let map = "maps/q3ctf3.bsp"

    @Test("The world's map holds the casters' depths, some in shadow and some lit; r_fog 0 lets the maps go")
    func drawsTheWorld() throws {
        let probe = try WorldViewProbe(map: Self.map, width: 320, height: 240)
        #expect(probe.scene.encoder.fogShadows == nil)
        try PixelFogWorldTests.reload(probe, map: Self.map, fog: .volumetric)
        let shadows = try #require(probe.scene.encoder.fogShadows)
        let setup = try #require(probe.scene.planner?.volumetric?.shadows?.sun)
        let world = try #require(probe.scene.world)
        let materials = try #require(probe.scene.materials)
        let sun = try #require(SunSetup.sun(of: world, registry: materials))
        #expect(simd_length(sun.light) > 0)
        let casters = ShadowCasters(world: world, registry: materials)
        #expect(casters.indices.count > 3_000)
        let depths = try ShadowReadback.depths(of: try #require(shadows.worldMap), renderer: probe.scene.renderer)
        let size = SunSetup.worldResolution
        // Eight world units of depth, for a slanted triangle's change across one texel.
        let tolerance = 8 / (setup.world.heights.upperBound - setup.world.heights.lowerBound)
        var lit = 0
        var shadowed = 0
        var missing = 0
        for first in stride(from: 0, to: casters.indices.count, by: 3) {
            let corners = (0..<3).map { casters.points[Int(casters.indices[first + $0])] }
            let centroid = (corners[0] + corners[1] + corners[2]) / 3
            let place = setup.world.mapPlace(of: Vector3(centroid.x, centroid.y, centroid.z))
            let x = min(max(Int(place.x * Float(size)), 0), size - 1)
            let y = min(max(Int(place.y * Float(size)), 0), size - 1)
            let depth = depths[y * size + x]
            if depth > place.z + tolerance {
                missing += 1
            } else if depth < place.z - tolerance {
                shadowed += 1
            } else {
                lit += 1
            }
        }
        let count = casters.indices.count / 3
        #expect(lit > count / 10 && shadowed > count / 10, "lit \(lit), shadowed \(shadowed) of \(count)")
        // A sliver thinner than a texel may cover no texel centre.
        #expect(missing < count / 50, "\(missing) of \(count) centroids not in the map")
        try PixelFogWorldTests.reload(probe, map: Self.map, fog: .vertex)
        #expect(probe.scene.encoder.fogShadows == nil)
        #expect(probe.scene.planner?.volumetric == nil)
    }

    @Test("The map of moving things is empty without entities and holds a model drawn beside the viewer")
    func drawsMovingThings() throws {
        let probe = try WorldViewProbe(map: Self.map, width: 320, height: 240)
        try PixelFogWorldTests.reload(probe, map: Self.map, fog: .volumetric)
        let shadows = try #require(probe.scene.encoder.fogShadows)
        let setup = try #require(probe.scene.planner?.volumetric?.shadows?.sun)
        let fog = try #require(probe.scene.world?.fogs.dropFirst().first)
        let view = PixelFogWorldTests.view(into: fog)
        _ = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000)
        let empty = try ShadowReadback.depths(of: try #require(shadows.movingMap), renderer: probe.scene.renderer)
        #expect(empty.allSatisfy { $0 == 1 })
        var entity = RenderEntity()
        entity.model = probe.scene.registerModel("models/players/sarge/lower.md3")
        entity.origin = view.origin + Vector3(96, 0, -40)
        entity.oldOrigin = entity.origin
        entity.lightingOrigin = entity.origin
        entity.axis = Axis(Angles(pitch: 0, yaw: 180, roll: 0))
        _ = try probe.draw(view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000, entities: [entity])
        let drawn = try ShadowReadback.depths(of: try #require(shadows.movingMap), renderer: probe.scene.renderer)
        let projection = SunProjection.around(
            view.origin, direction: setup.world.direction, extent: SunSetup.movingExtent,
            resolution: SunSetup.movingResolution, depthFrom: setup.world)
        let size = SunSetup.movingResolution
        let covered = drawn.filter { $0 < 1 }.count
        #expect(covered > 20 && covered < size * size / 100, "\(covered) texels covered")
        // The legs' origin is inside them, so their silhouette covers its texel, nearer the sun than it.
        let place = projection.mapPlace(of: entity.origin)
        let depth = drawn[Int(place.y * Float(size)) * size + Int(place.x * Float(size))]
        #expect(depth < place.z, "depth \(depth) at the legs, which are at \(place.z)")
    }
}
