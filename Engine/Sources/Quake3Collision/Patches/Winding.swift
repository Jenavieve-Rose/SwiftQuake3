// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A convex, flat polygon (`winding_t`, `cm_polylib.c`).
///
/// ``PatchFacetBuilder`` starts with one that covers a facet's whole plane and cuts it with the facet's borders.
///
/// ```swift
/// let whole = try Winding(covering: floor)
/// let half = whole.cut(normal: Vector3(1, 0, 0), distance: 0)
/// ```
struct Winding {
    /// How far the world can reach along an axis, in world units (`MAX_MAP_BOUNDS`, `cm_polylib.h`).
    static let maximumReach: Float = 65535

    /// The corners in order, at least one.
    private(set) var points: [Vector3]

    /// The box round the corners (`WindingBounds`).
    var bounds: Bounds { Bounds(containing: points) }

    /// Creates a square that covers a plane as far as the world can reach (`BaseWindingForPlane`).
    ///
    /// - Parameter plane: The plane.
    /// - Throws: `EngineError.drop(_:)` when the plane's normal isn't a number.
    init(covering plane: Plane) throws(EngineError) {
        let normal = plane.normal
        var major: Int?
        var largest = -Self.maximumReach
        for axis in 0..<3 where abs(normal[axis]) > largest {
            major = axis
            largest = abs(normal[axis])
        }
        guard let major else { throw .drop("BaseWindingForPlane: no axis found") }
        var up = major == 2 ? Vector3(1, 0, 0) : Vector3(0, 0, 1)
        up += normal * -up.dot(normal)
        up.normalize()
        let origin = normal * plane.distance
        let right = up.cross(normal) * Self.maximumReach
        up *= Self.maximumReach
        points = [origin - right + up, origin + right + up, origin + right - up, origin - right - up]
    }

    /// Returns the part in front of a plane (`ChopWindingInPlace`).
    ///
    /// - Parameters:
    ///   - normal: The direction of the plane's front, of unit length.
    ///   - distance: The plane's distance from the origin along the normal, in world units.
    /// - Returns: The part, or `nil` when nothing is more than ``CollisionEpsilon/facetCut`` in front.
    func cut(normal: Vector3, distance: Float) -> Winding? {
        let epsilon = CollisionEpsilon.facetCut
        let distances = points.map { $0.dot(normal) - distance }
        guard distances.contains(where: { $0 > epsilon }) else { return nil }
        guard distances.contains(where: { $0 < -epsilon }) else { return self }
        var result = self
        result.points.removeAll(keepingCapacity: true)
        for (index, point) in points.enumerated() {
            let here = distances[index]
            if here >= -epsilon { result.points.append(point) }
            let following = (index + 1) % points.count
            let there = distances[following]
            let crosses = (here > epsilon && there < -epsilon) || (here < -epsilon && there > epsilon)
            guard crosses else { continue }
            var middle = point + here / (here - there) * (points[following] - point)
            // Where the plane is axial its distance is exact, and the sum above isn't.
            for axis in 0..<3 where abs(normal[axis]) == 1 { middle[axis] = normal[axis] * distance }
            result.points.append(middle)
        }
        return result
    }
}
