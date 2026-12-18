// SPDX-License-Identifier: GPL-2.0-or-later
// The repaired volume shadows of `cg_shadows 5` (doc D-23), mended from id's `RB_ShadowTessEnd`
// (`code/renderer/tr_shadows.c`).

import Quake3Foundation
import simd

/// One `cg_shadows 5` volume still to build: a model batch's points, its triangles that face away from the light,
/// and where the batch stands.
///
/// ``FramePlanner/addClosedShadowVolume(placement:)`` records one for each shadow batch, and
/// ``FramePlanner/finishClosedShadows()`` builds them all at once, on several cores when `com_parallel` is on. A
/// job holds everything its volume depends on but the world's casters, so ``volume(in:)`` gives the same points and
/// indexes on any core.
///
/// ```swift
/// let volumes = ParallelStage.mapNow(jobs, isParallel: true) { job in job.volume(in: world) }
/// ```
struct ClosedShadowJob: Sendable {
    /// A built volume: its points, then its triangles.
    struct Volume: Sendable {
        /// The batch's points where they are, then each one pushed away from the light, in the entity's space.
        var vertices: [SurfaceVertex]

        /// Three indexes in ``vertices`` for each triangle: the near end turned round, the far end, and the sides.
        var indices: [UInt32]
    }

    /// The colour of the volume's points, id's 0.2 grey, which the stencil passes never write.
    static let colour = SIMD4<UInt8>(51, 51, 51, 255)

    /// The index in ``FramePlan/draws`` of the first of the volume's two draws; the second follows it.
    var firstDraw: Int

    /// The batch's points, in the entity's space.
    var points: [Vector3]

    /// The batch's triangles that face away from the light, as indexes in ``points``.
    var triangles: [SIMD3<UInt32>]

    /// The unit direction toward the entity's light, in the entity's space.
    var light: Vector3

    /// The matrix that takes the entity's space to the world.
    var worldFromEntity: simd_float4x4

    /// Returns the closed volume: the dark triangles turned round as its near end, their copies pushed away from the
    /// light as its far end, and a side for every edge on the silhouette.
    ///
    /// An edge of a dark triangle is on the silhouette when no other dark triangle has it the other way round. Each
    /// point is pushed as ``lengths(in:)`` says.
    ///
    /// - Parameter world: The world's casters that end the volume, or `nil` to push every point 512 units.
    /// - Returns: The volume, its indexes counted from its first point.
    func volume(in world: ShadowCasters?) -> Volume {
        let count = points.count
        // Each edge of a dark triangle as `start << 32 | end`, sorted to be searched: cheaper than hashing.
        var darkEdges: [UInt64] = []
        darkEdges.reserveCapacity(triangles.count * 3)
        for triangle in triangles {
            darkEdges.append(Self.edgeKey(triangle.x, triangle.y))
            darkEdges.append(Self.edgeKey(triangle.y, triangle.z))
            darkEdges.append(Self.edgeKey(triangle.z, triangle.x))
        }
        darkEdges.sort()
        let far = { (index: UInt32) in index + UInt32(count) }
        var indices: [UInt32] = []
        indices.reserveCapacity(triangles.count * 6)
        // A side between the start and end of a dark edge whose twin isn't dark: the silhouette.
        func addSide(_ start: UInt32, _ end: UInt32) {
            guard !Self.sortedKeys(darkEdges, contain: Self.edgeKey(end, start)) else { return }
            indices.append(start)
            indices.append(end)
            indices.append(far(end))
            indices.append(start)
            indices.append(far(end))
            indices.append(far(start))
        }
        for triangle in triangles {
            let (a, b, c) = (triangle.x, triangle.y, triangle.z)
            // The near end, turned round to face the light; the far end as it was.
            indices.append(a)
            indices.append(c)
            indices.append(b)
            indices.append(far(a))
            indices.append(far(b))
            indices.append(far(c))
            addSide(a, b)
            addSide(b, c)
            addSide(c, a)
        }
        var vertices: [SurfaceVertex] = []
        vertices.reserveCapacity(2 * count)
        for point in points { vertices.append(SurfaceVertex(position: point, normal: .zero, colour: Self.colour)) }
        for (point, length) in zip(points, lengths(in: world)) {
            vertices.append(SurfaceVertex(position: point - light * length, normal: .zero, colour: Self.colour))
        }
        return Volume(vertices: vertices, indices: indices)
    }

    /// Returns how far each point is pushed away from the light, in the entity's units.
    ///
    /// The pushes are ``ShadowCasters/volumeLengths(of:towardLight:within:margin:minimum:)``'s, worked out in the
    /// world and scaled back into the entity's space.
    ///
    /// - Parameter world: The world's casters, or `nil` when there are none.
    /// - Returns: One distance for each point: ``FramePlanner/closedShadowMargin`` past the plane of the first world
    ///   surface under the batch's centre, from ``FramePlanner/closedShadowMinimum`` to 512 units; 512 for each
    ///   without such a surface.
    func lengths(in world: ShadowCasters?) -> [Float] {
        let fallback = [Float](repeating: FramePlanner.shadowLength, count: points.count)
        guard let world else { return fallback }
        let turned = worldFromEntity * SIMD4(light, 0)
        let scale = simd_length(Vector3(turned.x, turned.y, turned.z))
        guard scale > 0 else { return fallback }
        let worldPoints = points.map { point in
            let placed = worldFromEntity * SIMD4(point, 1)
            return Vector3(placed.x, placed.y, placed.z)
        }
        guard
            let lengths = world.volumeLengths(
                of: worldPoints, towardLight: Vector3(turned.x, turned.y, turned.z) / scale,
                within: FramePlanner.shadowLength, margin: FramePlanner.closedShadowMargin,
                minimum: FramePlanner.closedShadowMinimum)
        else { return fallback }
        return lengths.map { $0 / scale }
    }

    /// Returns the key of the edge from point `start` to point `end`: `start` in the high 32 bits, `end` in the low.
    ///
    /// - Parameters:
    ///   - start: The edge's first point, an index in ``points``.
    ///   - end: The edge's second point.
    /// - Returns: The key; the edge the other way round has a different one.
    static func edgeKey(_ start: UInt32, _ end: UInt32) -> UInt64 {
        UInt64(start) << 32 | UInt64(end)
    }

    /// Returns `true` if `keys`, sorted in increasing order, holds `key`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - keys: The keys, sorted.
    ///   - key: The key to find.
    /// - Returns: Whether `key` is among `keys`.
    /// - Complexity: O(log *n*).
    static func sortedKeys(_ keys: [UInt64], contain key: UInt64) -> Bool {
        var low = 0
        var high = keys.count
        while low < high {
            let middle = (low + high) / 2
            if keys[middle] < key { low = middle + 1 } else { high = middle }
        }
        return low < keys.count && keys[low] == key
    }
}
