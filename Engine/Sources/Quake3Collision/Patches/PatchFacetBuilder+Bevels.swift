// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension PatchFacetBuilder {
    /// Returns the part of a plane that borders enclose (the first half of `CM_ValidateFacet`).
    ///
    /// - Parameters:
    ///   - plane: The plane's index.
    ///   - borders: The borders.
    /// - Returns: The part, or `nil` when the borders leave nothing.
    /// - Throws: `EngineError.drop(_:)` when the plane's normal isn't a number.
    func winding(on plane: Int, inside borders: [PatchBorder]) throws(EngineError) -> Winding? {
        var winding: Winding? = try Winding(covering: planes.planes[plane])
        for border in borders { winding = winding.flatMap { cut($0, by: border) } }
        return winding
    }

    /// Returns the part of a polygon that is on a facet's side of a border.
    ///
    /// - Parameters:
    ///   - winding: The polygon.
    ///   - border: The border.
    /// - Returns: The part, or `nil` when there is none.
    private func cut(_ winding: Winding, by border: PatchBorder) -> Winding? {
        let plane = planes.planes[border.planeIndex]
        if border.isInward { return winding.cut(normal: plane.normal, distance: plane.distance) }
        return winding.cut(normal: plane.normal.negated, distance: -plane.distance)
    }

    /// Adds planes that keep a box from hitting a facet beyond its edges (`CM_AddFacetBevels`).
    ///
    /// They are the axial planes round the facet, then slanted planes through its edges, then the facet's own plane
    /// turned round.
    ///
    /// - Parameters:
    ///   - facet: The facet's borders, which get the bevels.
    ///   - surface: The index of the facet's plane.
    ///   - winding: The facet's shape.
    /// - Throws: `EngineError.drop(_:)` when the surface needs too many planes.
    mutating func addBevels(
        to facet: inout [PatchBorder], on surface: Int, shape winding: Winding
    ) throws(EngineError) {
        let bounds = winding.bounds
        for axis in 0..<3 {
            for direction in [-1, 1] as [Float] {
                var normal = Vector3.zero
                normal[axis] = direction
                let plane = Plane(
                    normal: normal, distance: direction == 1 ? bounds.maximum[axis] : -bounds.minimum[axis])
                guard isNew(plane, in: facet, on: surface) else { continue }
                let (index, isFlipped) = try planes.index(of: plane)
                facet.append(PatchBorder(planeIndex: index, isInward: isFlipped))
            }
        }
        for (index, point) in winding.points.enumerated() {
            let next = winding.points[(index + 1) % winding.points.count]
            guard let edge = Self.slantedDirection(from: next, to: point) else { continue }
            try addEdgeBevels(to: &facet, on: surface, shape: winding, at: point, along: edge)
        }
        facet.append(PatchBorder(planeIndex: surface, isInward: true))
    }

    /// Returns the direction of an edge that needs slanted bevels.
    ///
    /// - Parameters:
    ///   - start: One end of the edge.
    ///   - end: The other end.
    /// - Returns: The direction, of unit length, or `nil` when the edge is very short or runs along an axis.
    private static func slantedDirection(from start: Vector3, to end: Vector3) -> Vector3? {
        var direction = end - start
        guard !(direction.normalize() < CollisionEpsilon.shortestBevelEdge) else { return nil }
        // `CM_SnapVector` makes a direction that is almost an axis into one, and axes are left out here.
        let isAxial = (0..<3).contains { axis in
            Double(abs(direction[axis] - 1)) < CollisionEpsilon.samePlaneNormal
                || Double(abs(direction[axis] + 1)) < CollisionEpsilon.samePlaneNormal
        }
        return isAxial ? nil : direction
    }

    /// Adds the bevels through one edge that keep the whole facet behind them.
    ///
    /// - Parameters:
    ///   - facet: The facet's borders, which get the bevels.
    ///   - surface: The index of the facet's plane.
    ///   - winding: The facet's shape.
    ///   - point: A point of the edge.
    ///   - edge: The edge's direction, of unit length.
    /// - Throws: `EngineError.drop(_:)` when the surface needs too many planes.
    private mutating func addEdgeBevels(
        to facet: inout [PatchBorder], on surface: Int, shape winding: Winding, at point: Vector3, along edge: Vector3
    ) throws(EngineError) {
        for axis in 0..<3 {
            for direction in [-1, 1] as [Float] {
                var along = Vector3.zero
                along[axis] = direction
                var normal = edge.cross(along)
                guard !(normal.normalize() < CollisionEpsilon.shortestBevelEdge) else { continue }
                let plane = Plane(normal: normal, distance: point.dot(normal))
                let isBehind = winding.points.allSatisfy {
                    !(Double($0.dot(normal) - plane.distance) > CollisionEpsilon.bevelCorner)
                }
                guard isBehind, isNew(plane, in: facet, on: surface) else { continue }
                let (index, isFlipped) = try planes.index(of: plane)
                let border = PatchBorder(planeIndex: index, isInward: isFlipped)
                // A bevel that would cut the whole facet away is left out, though its plane stays in the list.
                if cut(winding, by: border) != nil { facet.append(border) }
            }
        }
    }

    /// Returns whether a plane differs from a facet's own and from all its borders.
    ///
    /// - Parameters:
    ///   - plane: The plane.
    ///   - facet: The facet's borders.
    ///   - surface: The index of the facet's plane.
    /// - Returns: `true` when no plane there is almost the same or its opposite.
    private func isNew(_ plane: Plane, in facet: [PatchBorder], on surface: Int) -> Bool {
        planes.planes[surface].match(plane) == nil
            && facet.allSatisfy { planes.planes[$0.planeIndex].match(plane) == nil }
    }
}
