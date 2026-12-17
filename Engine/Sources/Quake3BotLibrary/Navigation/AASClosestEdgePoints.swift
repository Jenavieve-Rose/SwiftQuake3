// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_ClosestEdgePoints`, `VectorBetweenVectors`, `VectorDistance`)

import Quake3Foundation

/// The closest points between edges of two floors found so far, kept as two pairs whose middles are used
/// (`beststart`, `beststart2`, `bestend`, `bestend2` and `bestdist` of `AAS_Reachability_Jump`).
///
/// ``consider(_:_:_:_:plane1:plane2:)`` takes each pair of edges in turn. A pair nearer than the best by half a unit
/// or more replaces both pairs; one about as near widens them, so that the middles fall between the nearest
/// stretches of the two floors.
///
/// ```swift
/// var closest = AASClosestEdgePoints()
/// closest.consider(v1, v2, v3, v4, plane1: floor, plane2: otherFloor)
/// let start = (closest.start1 + closest.start2) * 0.5
/// ```
struct AASClosestEdgePoints {
    /// The distance between the closest points, in units.
    var distance: Float = 999_999

    /// One end of the stretch of the first floor's edges nearest the second floor.
    var start1 = Vector3.zero

    /// The other end of that stretch.
    var start2 = Vector3.zero

    /// One end of the stretch of the second floor's edges nearest the first floor.
    var end1 = Vector3.zero

    /// The other end of that stretch.
    var end2 = Vector3.zero

    /// Takes in a pair of edges, one of each floor (`AAS_ClosestEdgePoints`).
    ///
    /// Each end of one edge is dropped onto the other edge's line, seen from above, and lifted to the other
    /// floor's plane; when it lands between that edge's ends the distance counts. When none lands, the distances
    /// between the ends count.
    ///
    /// - Parameters:
    ///   - v1: The first floor's edge's first end.
    ///   - v2: Its second end.
    ///   - v3: The second floor's edge's first end.
    ///   - v4: Its second end.
    ///   - plane1: The first floor's plane.
    ///   - plane2: The second floor's plane.
    mutating func consider(
        _ v1: Vector3, _ v2: Vector3, _ v3: Vector3, _ v4: Vector3, plane1: AASPlane, plane2: AASPlane
    ) {
        var dir1 = v2 - v1
        var dir2 = v4 - v3
        dir1.z = 0
        dir2.z = 0
        var (p1, p2) = Self.dropped(v1, v2, onto: v3, direction: dir2)
        var (p3, p4) = Self.dropped(v3, v4, onto: v1, direction: dir1)
        p1.z = Self.height(of: p1, on: plane2)
        p2.z = Self.height(of: p2, on: plane2)
        p3.z = Self.height(of: p3, on: plane1)
        p4.z = Self.height(of: p4, on: plane1)
        var found = false
        if Self.isBetween(p1, v3, v4) {
            take(start: v1, end: p1)
            found = true
        }
        if Self.isBetween(p2, v3, v4) {
            take(start: v2, end: p2)
            found = true
        }
        if Self.isBetween(p3, v1, v2) {
            take(start: p3, end: v3)
            found = true
        }
        if Self.isBetween(p4, v1, v2) {
            take(start: p4, end: v4)
            found = true
        }
        guard !found else { return }
        for (start, end) in [(v1, v3), (v1, v4), (v2, v3), (v2, v4)] {
            let distance = (end - start).length
            if distance < self.distance { replace(start: start, end: end, distance: distance) }
        }
    }

    /// Takes in a pair of points, one on each floor: a nearer one replaces the stretches, one within half a unit of
    /// the best widens them.
    ///
    /// - Parameters:
    ///   - start: The point on the first floor.
    ///   - end: The point on the second floor.
    private mutating func take(start: Vector3, end: Vector3) {
        let distance = (end - start).length
        if Double(distance) > Double(self.distance) - 0.5, Double(distance) < Double(self.distance) + 0.5 {
            Self.widen(&start1, &start2, with: start)
            Self.widen(&end1, &end2, with: end)
        } else if distance < self.distance {
            replace(start: start, end: end, distance: distance)
        }
    }

    /// Makes one pair of points the whole of both stretches.
    ///
    /// - Parameters:
    ///   - start: The point on the first floor.
    ///   - end: The point on the second floor.
    ///   - distance: The distance between them.
    private mutating func replace(start: Vector3, end: Vector3, distance: Float) {
        self.distance = distance
        start1 = start
        start2 = start
        end1 = end
        end2 = end
    }

    /// Moves the nearer end of a stretch out to a point when that makes the stretch longer.
    ///
    /// - Parameters:
    ///   - first: The stretch's first end.
    ///   - second: Its second end.
    ///   - point: The new point.
    private static func widen(_ first: inout Vector3, _ second: inout Vector3, with point: Vector3) {
        let distance1 = (point - first).length
        let distance2 = (point - second).length
        let span = (second - first).length
        if distance1 > distance2 {
            if distance1 > span { second = point }
        } else if distance2 > span {
            first = point
        }
    }

    /// Returns the points where two ends of one edge drop, seen from above, onto the line of another.
    ///
    /// - Parameters:
    ///   - a: The first end.
    ///   - b: The second end.
    ///   - origin: A point of the other line.
    ///   - direction: The other line's horizontal direction.
    /// - Returns: The two points, with 0 heights.
    private static func dropped(
        _ a: Vector3, _ b: Vector3, onto origin: Vector3, direction: Vector3
    ) -> (Vector3, Vector3) {
        guard direction.x != 0 else {
            return (Vector3(origin.x, a.y, 0), Vector3(origin.x, b.y, 0))
        }
        let slope = direction.y / direction.x
        let offset = origin.y - slope * origin.x
        let shift = slope * direction.x + offset * direction.y
        let x1 = (a.dot(direction) - shift) / direction.x
        let x2 = (b.dot(direction) - shift) / direction.x
        return (Vector3(x1, slope * x1 + offset, 0), Vector3(x2, slope * x2 + offset, 0))
    }

    /// Returns the height of a plane above a point's place (`(dist - normal · p) / normal.z` with the point's
    /// height 0).
    ///
    /// - Parameters:
    ///   - point: The point, with a height of 0.
    ///   - plane: The plane.
    /// - Returns: The height.
    private static func height(of point: Vector3, on plane: AASPlane) -> Float {
        (plane.distance - plane.normal.dot(point)) / plane.normal.z
    }

    /// Returns `true` if a point lies between two others, measured by the angle it sees them at; otherwise,
    /// `false` (`VectorBetweenVectors`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - first: The first end.
    ///   - second: The second end.
    /// - Returns: Whether the directions to the ends point at least 90 degrees apart.
    private static func isBetween(_ point: Vector3, _ first: Vector3, _ second: Vector3) -> Bool {
        (point - first).dot(point - second) <= 0
    }
}
