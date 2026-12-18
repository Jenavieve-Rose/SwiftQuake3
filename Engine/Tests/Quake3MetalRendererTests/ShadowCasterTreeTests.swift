// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// The tree over the world's casting surfaces gives the same first hits as testing every surface in order.
///
/// `cg_shadows 5` ends each volume at the first world surface under its model
/// (``ShadowCasters/firstHit(from:along:within:)``). The tree only skips surfaces a ray can't reach, so on
/// `q3dm1` thousands of seeded rays must hit the same triangle at the same distance as the scan the tree replaced.
@Suite(
    "Shadow caster tree", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct ShadowCasterTreeTests {
    @Test("Every ray's first hit equals the scan of every surface")
    func equalsTheScan() throws {
        let probe = try ClosedShadowTests.probe()
        let casters = try #require(probe.scene.planner?.modelShadowWorld)
        #expect(!casters.tree.nodes.isEmpty)
        var random = SeededGenerator(seed: 0x5EED_CA57)
        let box = casters.bounds
        var hits = 0
        for _ in 0..<4_000 {
            let origin = Vector3(
                Float.random(in: box.minimum.x...box.maximum.x, using: &random),
                Float.random(in: box.minimum.y...box.maximum.y, using: &random),
                Float.random(in: box.minimum.z...box.maximum.z, using: &random))
            var direction = Vector3(
                Float.random(in: -1...1, using: &random), Float.random(in: -1...1, using: &random),
                Float.random(in: -1...1, using: &random))
            guard simd_length(direction) > 0.1 else { continue }
            direction = simd_normalize(direction)
            let maximum = Float.random(in: 16...1_024, using: &random)
            let found = casters.firstHit(from: origin, along: direction, within: maximum)
            let expected = Self.scan(casters, from: origin, along: direction, within: maximum)
            #expect(found?.distance == expected?.distance && found?.normal == expected?.normal)
            if found != nil { hits += 1 }
        }
        #expect(hits > 500)
    }

    /// Returns the first hit as ``ShadowCasters/firstHit(from:along:within:)`` found it before the tree, by testing
    /// every surface whose box comes near the ray, in order.
    ///
    /// - Parameters:
    ///   - casters: The world's casting surfaces.
    ///   - origin: Where the ray starts, in world units.
    ///   - direction: Its unit direction.
    ///   - maximum: The longest distance looked at, in world units.
    /// - Returns: The distance to the nearest crossing and the crossed triangle's unit normal, or `nil`.
    static func scan(_ casters: ShadowCasters, from origin: Vector3, along direction: Vector3, within maximum: Float)
        -> (distance: Float, normal: Vector3)?
    {
        let middle = origin + direction * (maximum / 2)
        var best: (distance: Float, normal: Vector3)?
        for surface in casters.surfaces where surface.isNear(middle, radius: maximum / 2) {
            for first in stride(from: surface.indices.lowerBound, to: surface.indices.upperBound, by: 3) {
                let corners = (0..<3).map { offset in
                    let point = casters.points[Int(casters.indices[first + offset])]
                    return Vector3(point.x, point.y, point.z)
                }
                let edge1 = corners[1] - corners[0]
                let edge2 = corners[2] - corners[0]
                let cross = simd_cross(direction, edge2)
                let determinant = simd_dot(edge1, cross)
                guard abs(determinant) > 1e-6 else { continue }
                let offset = origin - corners[0]
                let u = simd_dot(offset, cross) / determinant
                guard u >= 0, u <= 1 else { continue }
                let q = simd_cross(offset, edge1)
                let v = simd_dot(direction, q) / determinant
                guard v >= 0, u + v <= 1 else { continue }
                let distance = simd_dot(edge2, q) / determinant
                guard distance > 0, distance <= maximum, distance < best?.distance ?? .infinity else { continue }
                best = (distance, simd_normalize(simd_cross(edge1, edge2)))
            }
        }
        return best
    }
}
