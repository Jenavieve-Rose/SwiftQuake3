// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The side of a plane a point is on (`SIDE_FRONT` and the rest, `cm_polylib.h`).
///
/// ``PatchPlaneList/side(of:from:)`` gives one.
///
/// ```swift
/// if planes.side(of: 0, from: point) == .on { return }
/// ```
enum PlaneSide {
    /// The side the normal points to.
    case front

    /// The side the normal points away from.
    case back

    /// Within ``CollisionEpsilon/planeTriangle`` of the plane.
    case on
}

/// The planes of one curved surface while it is built, each once (`planes`, `cm_patch.c`).
///
/// Planes that are almost the same share an entry, which keeps the traces fast and neighbouring facets tight.
///
/// ```swift
/// var planes = PatchPlaneList()
/// let index = try planes.index(through: first, second, third)
/// ```
struct PatchPlaneList {
    /// The planes in the order they were added.
    private(set) var planes: [Plane] = []

    /// Returns the plane through three points, and adds it when no plane is close to all of them (`CM_FindPlane`).
    ///
    /// The front is the side from which the points run clockwise.
    ///
    /// - Parameters:
    ///   - first: The first point.
    ///   - second: The second point.
    ///   - third: The third point.
    /// - Returns: The plane's index, or `nil` when the points lie on one line.
    /// - Throws: `EngineError.drop(_:)` when there are too many planes.
    mutating func index(
        through first: Vector3, _ second: Vector3, _ third: Vector3
    ) throws(EngineError) -> Int? {
        guard let plane = Plane(through: first, second, third) else { return nil }
        for (index, candidate) in planes.enumerated() where !(plane.normal.dot(candidate.normal) < 0) {
            if [first, second, third].allSatisfy({ side(of: index, from: $0) == .on }) { return index }
        }
        return try append(plane)
    }

    /// Returns a plane that is almost the same as another one or its opposite, and adds it when there is none
    /// (`CM_FindPlane2`).
    ///
    /// - Parameter plane: The plane to find.
    /// - Returns: The index, and whether the plane there faces the opposite way.
    /// - Throws: `EngineError.drop(_:)` when there are too many planes.
    mutating func index(of plane: Plane) throws(EngineError) -> (index: Int, isFlipped: Bool) {
        for (index, candidate) in planes.enumerated() {
            if let isFlipped = candidate.match(plane) { return (index, isFlipped) }
        }
        return (try append(plane), false)
    }

    /// Returns the side of a plane that a point is on (`CM_PointOnPlaneSide`).
    ///
    /// - Parameters:
    ///   - index: The plane's index.
    ///   - point: The point.
    /// - Returns: The side.
    func side(of index: Int, from point: Vector3) -> PlaneSide {
        let distance = Double(point.dot(planes[index].normal) - planes[index].distance)
        if distance > CollisionEpsilon.planeTriangle { return .front }
        if distance < -CollisionEpsilon.planeTriangle { return .back }
        return .on
    }

    /// Adds a plane.
    ///
    /// - Parameter plane: The plane.
    /// - Returns: Its index.
    /// - Throws: `EngineError.drop(_:)` when there are too many.
    private mutating func append(_ plane: Plane) throws(EngineError) -> Int {
        guard planes.count < PatchCollider.maximumPlaneCount else { throw .drop("MAX_PATCH_PLANES") }
        planes.append(plane)
        return planes.count - 1
    }
}

extension Plane {
    /// Returns whether another plane is almost this one or its opposite (`CM_PlaneEqual`, `cm_patch.c`).
    ///
    /// ```swift
    /// floor.match(ceiling)  // nil
    /// ```
    ///
    /// - Parameter other: The other plane.
    /// - Returns: `false` when they face the same way, `true` when they face opposite ways, or `nil` when they are
    ///   different planes.
    func match(_ other: Plane) -> Bool? {
        if isClose(normal: other.normal, distance: other.distance) { return false }
        if isClose(normal: other.normal.negated, distance: -other.distance) { return true }
        return nil
    }

    /// Returns whether a plane's numbers are almost this one's.
    ///
    /// - Parameters:
    ///   - normal: The plane's normal.
    ///   - distance: The plane's distance.
    /// - Returns: `true` when every number is within its epsilon.
    private func isClose(normal: Vector3, distance: Float) -> Bool {
        (0..<3).allSatisfy { Double(abs(self.normal[$0] - normal[$0])) < CollisionEpsilon.samePlaneNormal }
            && Double(abs(self.distance - distance)) < CollisionEpsilon.samePlaneDistance
    }
}

extension Vector3 {
    /// The vector that points the opposite way (`VectorNegate`, `q_shared.h`).
    ///
    /// The prefix operator of `SIMD3` subtracts from zero, which turns 0 into 0 and not into −0 as id's macro
    /// does.
    var negated: Vector3 { Vector3(-x, -y, -z) }
}
