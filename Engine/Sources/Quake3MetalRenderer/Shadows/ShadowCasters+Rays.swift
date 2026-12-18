// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
import simd

extension ShadowCasters {
    /// Returns where a ray first crosses one of the world's casting triangles, from either side.
    ///
    /// The repaired volume shadows of `cg_shadows 5` (doc D-23) end at the first surface under their model. Only
    /// surfaces whose box the ray's segment passes through are tested, found through ``tree`` and cut short by the
    /// nearest hit so far, each triangle with the Möller–Trumbore test. Of hits at the same distance the one earliest
    /// in ``indices`` wins.
    ///
    /// ```swift
    /// if let hit = casters.firstHit(from: centre, along: -light, within: 512) { … }
    /// ```
    ///
    /// - Parameters:
    ///   - origin: Where the ray starts, in world units.
    ///   - direction: Its unit direction.
    ///   - maximum: The longest distance looked at, in world units.
    /// - Returns: The distance to the nearest crossing and the plane normal of the triangle crossed (unit length,
    ///   either side), or `nil` when there is none within `maximum`.
    /// - Complexity: About O(log *s* + *n*): the tree's boxes along the ray, then the triangles of the surfaces the
    ///   ray passes through.
    public func firstHit(from origin: Vector3, along direction: Vector3, within maximum: Float)
        -> (distance: Float, normal: Vector3)?
    {
        var best: (distance: Float, normal: Vector3)?
        // Where the best hit's triangle starts in ``indices``: of hits at the same distance the first in that order
        // wins, as when every surface was scanned in order.
        var bestFirst = Int.max
        tree.visit(from: origin, along: direction, within: maximum, margin: Self.rayMargin) { index in
            let surface = surfaces[index]
            for first in stride(from: surface.indices.lowerBound, to: surface.indices.upperBound, by: 3) {
                let corners = (corner(at: first), corner(at: first + 1), corner(at: first + 2))
                let edge1 = corners.1 - corners.0
                let edge2 = corners.2 - corners.0
                let cross = simd_cross(direction, edge2)
                let determinant = simd_dot(edge1, cross)
                guard abs(determinant) > 1e-6 else { continue }
                let offset = origin - corners.0
                let u = simd_dot(offset, cross) / determinant
                guard u >= 0, u <= 1 else { continue }
                let q = simd_cross(offset, edge1)
                let v = simd_dot(direction, q) / determinant
                guard v >= 0, u + v <= 1 else { continue }
                let distance = simd_dot(edge2, q) / determinant
                guard distance > 0, distance <= maximum else { continue }
                if let current = best?.distance {
                    guard distance < current || (distance == current && first < bestFirst) else { continue }
                }
                best = (distance, simd_normalize(simd_cross(edge1, edge2)))
                bestFirst = first
            }
            return best?.distance ?? maximum
        }
        return best
    }

    /// The distance by which ``firstHit(from:along:within:)`` widens each surface's box before testing the ray against
    /// it, in world units: enough that rounding in the box test never skips a surface the ray hits.
    static let rayMargin: Float = 1

    /// Returns the corner of the casters' triangles that the index at `position` names.
    ///
    /// - Parameter position: A position in ``indices``.
    /// - Returns: The corner, in world units.
    private func corner(at position: Int) -> Vector3 {
        let point = points[Int(indices[position])]
        return Vector3(point.x, point.y, point.z)
    }

    /// Returns how far to push each point of a model's shadow volume away from the light so the volume ends just
    /// past the first world surface under the model.
    ///
    /// The repaired volume shadows of `cg_shadows 5` (doc D-23) use it. A ray from the centre of the points' box
    /// goes away from the light to the first casting triangle (``firstHit(from:along:within:)``); each point is
    /// pushed until it is `margin` past that triangle's plane. A shadow so falls on the floor under its model and
    /// not on a floor below it or the far side of a wall behind it.
    ///
    /// ```swift
    /// let lengths = casters.volumeLengths(of: points, towardLight: light, within: 512, margin: 8, minimum: 4)
    /// ```
    ///
    /// - Parameters:
    ///   - points: The model's points, in world units.
    ///   - towardLight: The unit direction toward the light.
    ///   - maximum: The longest push, and how far past the box the ray looks, in world units.
    ///   - margin: How far past the surface's plane the volume ends, in world units.
    ///   - minimum: The shortest push, in world units.
    /// - Returns: One push for each point, from `minimum` to `maximum`; `nil` when no surface is within reach or
    ///   the one found lies almost along the light.
    /// - Complexity: O(*n*) in the points plus the triangles of the surfaces near the ray.
    public func volumeLengths(
        of points: [Vector3], towardLight: Vector3, within maximum: Float, margin: Float, minimum: Float
    ) -> [Float]? {
        guard !points.isEmpty else { return nil }
        let box = Bounds(containing: points)
        let centre = (box.minimum + box.maximum) / 2
        let radius = simd_length(box.maximum - centre)
        guard
            let hit = firstHit(from: centre, along: -towardLight, within: radius + maximum),
            abs(simd_dot(hit.normal, towardLight)) > 0.05
        else { return nil }
        let normal = simd_dot(hit.normal, towardLight) > 0 ? hit.normal : -hit.normal
        let plane = centre - towardLight * hit.distance
        let along = simd_dot(normal, towardLight)
        return points.map { point in
            let distance = (simd_dot(normal, point - plane) + margin) / along
            return min(max(distance, minimum), maximum)
        }
    }
}
