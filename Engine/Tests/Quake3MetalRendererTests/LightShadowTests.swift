// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// The six-sided shadow maps of dynamic lights under volumetric fog (14F.4, doc D-21).
///
/// The face maths is checked on the CPU; then two lights on `q3ctf3`, the brighter added last, are drawn under
/// Metal validation and their layers read back and checked against the world's casters and a model.
@Suite(
    "Light shadow maps", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct LightShadowTests {
    /// The map.
    static let map = "maps/q3ctf3.bsp"

    @Test("Each direction falls on the face of its largest component, inside the map, depth growing with distance")
    func facesCoverEveryDirection() {
        let projection = LightProjection(origin: Vector3(100, -50, 30), radius: 300)
        var generator = SeededGenerator(seed: 14)
        let margin = 1 / Float(ShadowMaps.lightResolution) * 0.999
        for _ in 0..<2_000 {
            let direction = simd_normalize(
                Vector3(
                    Float.random(in: -1...1, using: &generator), Float.random(in: -1...1, using: &generator),
                    Float.random(in: -1...1, using: &generator)))
            let near = projection.mapPlace(of: projection.origin + direction * 20)
            let far = projection.mapPlace(of: projection.origin + direction * 250)
            #expect(near.face == far.face)
            #expect(
                LightProjection.axes[near.face].forward.dot(direction) >= simd_reduce_max(simd_abs(direction)) - 1e-6)
            for place in [near.place, far.place] {
                #expect(place.x >= margin && place.x <= 1 - margin && place.y >= margin && place.y <= 1 - margin)
            }
            #expect(near.place.z > 0 && near.place.z < far.place.z && far.place.z < 1)
            #expect(abs(near.place.x - far.place.x) < 1e-4 && abs(near.place.y - far.place.y) < 1e-4)
        }
        for face in 0..<6 {
            let ahead = projection.mapPlace(of: projection.origin + LightProjection.axes[face].forward * 300)
            #expect(ahead.face == face && abs(ahead.place.z - 1) < 1e-5)
            #expect(abs(ahead.place.x - 0.5) < 1e-5 && abs(ahead.place.y - 0.5) < 1e-5)
        }
    }

    @Test("The brightest lights' faces hold the world's casters near them and a model beside them")
    func drawsLights() throws {
        let probe = try WorldViewProbe(map: Self.map, width: 320, height: 240)
        try PixelFogWorldTests.reload(probe, map: Self.map, fog: .volumetric)
        let shadows = try #require(probe.scene.encoder.fogShadows)
        let volumetric = try #require(probe.scene.planner?.volumetric)
        let setup = try #require(volumetric.shadows)
        let lightMaps = try #require(shadows.lightMaps)
        #expect(setup.lightCount == 4 && lightMaps.arrayLength == 24)
        let fog = try #require(probe.scene.world?.fogs.dropFirst().first)
        let view = PixelFogWorldTests.view(into: fog)
        // Only lights that reach a fog box get maps, without haze.
        #expect(!volumetric.hasHaze && volumetric.fogBounds.count == (probe.scene.world?.fogs.count ?? 0) - 1)
        #expect(!volumetric.reachesFog(view.origin, radius: 40) && volumetric.reachesFog(view.origin, radius: 60))
        #expect(!volumetric.reachesFog(fog.bounds.maximum + Vector3(repeating: 200), radius: 300))
        #expect(volumetric.reachesFog(fog.bounds.maximum + Vector3(repeating: 200), radius: 400))
        let dim = DynamicLight(
            origin: view.origin + Vector3(64, 32, 0), radius: 250, colour: Vector3(1, 0.5, 0.2), isAdditive: false)
        let bright = DynamicLight(origin: view.origin, radius: 300, colour: Vector3(1, 1, 1), isAdditive: false)
        var entity = RenderEntity()
        entity.model = probe.scene.registerModel("models/players/sarge/lower.md3")
        entity.origin = view.origin + Vector3(96, 0, -40)
        entity.oldOrigin = entity.origin
        entity.lightingOrigin = entity.origin
        entity.axis = Axis(Angles(pitch: 0, yaw: 180, roll: 0))
        _ = try probe.draw(
            view, fieldOfView: QualityWorldTests.fieldOfView, time: 10_000, entities: [entity], lights: [dim, bright])
        let depths = try ShadowReadback.depths(of: lightMaps, renderer: probe.scene.renderer)
        let size = ShadowMaps.lightResolution
        for (slot, light) in [bright, dim].enumerated() {
            let projection = LightProjection(origin: light.origin, radius: light.radius)
            func depth(at point: Vector3) -> (map: Float, own: Float) {
                let (face, place) = projection.mapPlace(of: point)
                let x = min(max(Int(place.x * Float(size)), 0), size - 1)
                let y = min(max(Int(place.y * Float(size)), 0), size - 1)
                return (depths[((6 * slot + face) * size + y) * size + x], place.z)
            }
            var lit = 0
            var shadowed = 0
            var missing = 0
            for surface in setup.casters.surfaces where surface.isNear(light.origin, radius: light.radius) {
                for first in stride(from: surface.indices.lowerBound, to: surface.indices.upperBound, by: 3) {
                    let corners = (0..<3).map { setup.casters.points[Int(setup.casters.indices[first + $0])] }
                    let centroid = (corners[0] + corners[1] + corners[2]) / 3
                    let point = Vector3(centroid.x, centroid.y, centroid.z)
                    let distance = simd_distance(point, light.origin)
                    guard distance > 8, distance < light.radius * 0.95 else { continue }
                    let (map, own) = depth(at: point)
                    // Perspective depth packs the far half tightly: compare as distances from the light.
                    let mapDistance = Self.distance(fromDepth: map, radius: projection.radius)
                    let ownDistance = Self.distance(fromDepth: own, radius: projection.radius)
                    if mapDistance > ownDistance + 4 {
                        missing += 1
                    } else if mapDistance < ownDistance - 4 {
                        shadowed += 1
                    } else {
                        lit += 1
                    }
                }
            }
            let count = lit + shadowed + missing
            #expect(count > 20 && lit > count / 4, "light \(slot): lit \(lit), shadowed \(shadowed) of \(count)")
            #expect(missing <= count / 20, "light \(slot): \(missing) of \(count) centroids not in the map")
            let legs = depth(at: entity.origin)
            #expect(legs.map < legs.own, "light \(slot): depth \(legs.map) at the legs, which are at \(legs.own)")
        }
        // The two faces of the unused slots were cleared and nothing was drawn in them.
        let unused = depths[(12 * size * size)...]
        #expect(unused.allSatisfy { $0 == 1 })
    }

    /// Returns the distance from a light along a face's axis that a depth in its maps stands for.
    ///
    /// - Parameters:
    ///   - depth: The depth, 0 at ``LightProjection/near`` to 1 at `radius`.
    ///   - radius: The light's radius, in world units.
    /// - Returns: The distance along the face's axis, in world units.
    static func distance(fromDepth depth: Float, radius: Float) -> Float {
        let near = LightProjection.near
        // depth = far / (far - near) × (w - near) / w, solved for w.
        let scale = radius / (radius - near)
        return scale * near / max(scale - depth, 1e-6)
    }
}
