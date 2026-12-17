// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing
import simd

@testable import Quake3MetalRenderer

/// The sun's parallel projections for its shadow maps (14F.3, doc D-21), checked on the CPU.
@Suite("Sun projection")
struct SunProjectionTests {
    /// A box like a small map's, in world units.
    static let box = Bounds(minimum: Vector3(-1024, -512, -128), maximum: Vector3(768, 1536, 640))

    /// Suns from the side, slanted, and straight overhead, which needs the other axis hint.
    static let directions = [Vector3(1, 0.3, 0.8), Vector3(-0.2, -0.7, 0.4), Vector3(0, 0, 1)]

    @Test("The world projection holds the whole box, nearest the sun at depth 0", arguments: directions)
    func coversTheBox(direction: Vector3) {
        let projection = SunProjection.world(direction: direction, bounds: Self.box)
        for corner in 0..<8 {
            let point = Vector3(
                corner & 1 == 0 ? Self.box.minimum.x : Self.box.maximum.x,
                corner & 2 == 0 ? Self.box.minimum.y : Self.box.maximum.y,
                corner & 4 == 0 ? Self.box.minimum.z : Self.box.maximum.z)
            let place = projection.mapPlace(of: point)
            #expect(place.x > 0 && place.x < 1 && place.y > 0 && place.y < 1, "corner \(corner): \(place)")
            #expect(place.z > 0 && place.z < 1, "corner \(corner): \(place)")
        }
        let centre = (Self.box.minimum + Self.box.maximum) / 2
        let nearer = projection.mapPlace(of: centre + projection.direction * 64)
        let farther = projection.mapPlace(of: centre)
        #expect(nearer.z < farther.z)
        #expect(abs(nearer.x - farther.x) < 1e-5 && abs(nearer.y - farther.y) < 1e-5)
    }

    @Test("The axes are of unit length, at right angles, and right × up is the sun's direction", arguments: directions)
    func axesAreOrthonormal(direction: Vector3) {
        let projection = SunProjection.world(direction: direction, bounds: Self.box)
        for axis in [projection.direction, projection.right, projection.up] {
            #expect(abs(simd_length(axis) - 1) < 1e-5)
        }
        #expect(abs(simd_dot(projection.right, projection.up)) < 1e-5)
        #expect(simd_length(simd_cross(projection.right, projection.up) - projection.direction) < 1e-5)
        #expect(simd_length(projection.direction - simd_normalize(direction)) < 1e-5)
    }

    @Test("The map around the viewer is centred on it, snapped to texels, at the world map's heights")
    func movingMapSnaps() {
        let direction = Self.directions[0]
        let world = SunProjection.world(direction: direction, bounds: Self.box)
        let viewer = Vector3(100, 200, 50)
        let projection = SunProjection.around(
            viewer, direction: direction, extent: SunSetup.movingExtent, resolution: SunSetup.movingResolution,
            depthFrom: world)
        let place = projection.mapPlace(of: viewer)
        let texel = 1 / Float(SunSetup.movingResolution)
        #expect(abs(place.x - 0.5) <= texel && abs(place.y - 0.5) <= texel)
        #expect(projection.heights == world.heights)
        #expect(abs(place.z - world.mapPlace(of: viewer).z) < 1e-5)
        // The map's centre sits on the texel grid: a point's distance across the light from it is whole texels
        // plus the point's own offset on the grid.
        let worldTexel = SunSetup.movingExtent / Float(SunSetup.movingResolution)
        for (axis, clip) in [(projection.right, place.x * 2 - 1), (projection.up, 1 - place.y * 2)] {
            let centre = simd_dot(viewer, axis) - clip * SunSetup.movingExtent / 2
            let texels = centre / worldTexel
            #expect(abs(texels - texels.rounded()) < 1e-2, "centre \(texels) texels")
        }
        let moved = SunProjection.around(
            viewer + projection.right * (worldTexel * 3), direction: direction, extent: SunSetup.movingExtent,
            resolution: SunSetup.movingResolution, depthFrom: world)
        let shift = (moved.mapPlace(of: viewer).x - place.x) / texel
        #expect(abs(shift + 3) < 1e-2, "moved \(shift) texels")
    }
}
