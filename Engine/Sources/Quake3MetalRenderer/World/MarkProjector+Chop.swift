// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_marks.c`.

import Quake3Assets
import Quake3Foundation
import Quake3Game

extension MarkProjector {
    /// Returns the surfaces a mark's box reaches that can take a mark, in the order id finds them
    /// (`R_BoxSurfaces_r`).
    ///
    /// The walk goes down the nodes, taking the front child first where the box is on both sides. A surface
    /// listed by several leaves is taken once. Faces are taken only when their plane crosses the box and they
    /// face the projection within 60 degrees; curves are always taken; other kinds never.
    ///
    /// - Parameters:
    ///   - box: The box the mark's volume fits in.
    ///   - direction: The projection's direction, of unit length.
    /// - Returns: At most 64 indexes of ``RenderWorld/surfaces``.
    func surfaces(in box: Bounds, direction: Vector3) -> [Int] {
        var seen = [Bool](repeating: false, count: world.surfaces.count)
        var found: [Int] = []
        var stack = [0]
        while let start = stack.popLast() {
            var index = start
            while let planeIndex = world.nodes[index].planeIndex {
                let sides = world.planes[planeIndex].sides(of: box)
                if sides == .front {
                    index = world.nodes[index].children.x
                } else if sides == .back {
                    index = world.nodes[index].children.y
                } else {
                    // The back child waits until everything under the front one is done.
                    stack.append(world.nodes[index].children.y)
                    index = world.nodes[index].children.x
                }
            }
            for mark in world.nodes[index].markSurfaces {
                if found.count >= Self.maximumSurfaces { break }
                let surface = world.markSurfaces[mark]
                if seen[surface] { continue }
                seen[surface] = true
                if takesMarks(world.surfaces[surface], box: box, direction: direction) { found.append(surface) }
            }
        }
        return found
    }

    /// Returns `true` if a surface can take a mark whose box is `box`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - surface: The surface.
    ///   - box: The mark's box.
    ///   - direction: The projection's direction.
    /// - Returns: Whether to look at it.
    private func takesMarks(_ surface: WorldSurface, box: Bounds, direction: Vector3) -> Bool {
        let material = materials[surface.material]
        if !material.surfaceFlags.isDisjoint(with: [.noImpact, .noMarks]) || material.contentFlags.contains(.fog) {
            return false
        }
        switch surface.shape {
        case .face(let face):
            let sides = face.plane.sides(of: box)
            if sides == .front || sides == .back { return false }
            return face.plane.normal.dot(direction) <= -0.5
        case .grid:
            return true
        default:
            return false
        }
    }

    /// Adds the fragments of a curve's triangles that face the projection; returns `true` when the fragments are
    /// full.
    ///
    /// Each cell of the curve's finest grid is two triangles, each kept when it faces against the projection,
    /// the first by more than 0.1 and the second by more than 0.05, as id's two thresholds are.
    ///
    /// - Parameters:
    ///   - grid: The curve.
    ///   - direction: The projection's direction.
    ///   - maximumPoints: The most points the answer may hold.
    ///   - maximumFragments: The most fragments it may hold.
    /// - Returns: Whether to stop.
    mutating func addFragments(
        of grid: PatchGrid, direction: Vector3, maximumPoints: Int, maximumFragments: Int
    ) -> Bool {
        func point(_ index: Int) -> Vector3 { grid.vertices[index].position + grid.vertices[index].normal * 0 }
        for row in 0..<max(grid.height - 1, 0) {
            for column in 0..<max(grid.width - 1, 0) {
                let corner = row * grid.width + column
                let cells = [
                    ([corner, corner + grid.width, corner + 1], Float(-0.1)),
                    ([corner + 1, corner + grid.width, corner + grid.width + 1], Float(-0.05)),
                ]
                for (indexes, threshold) in cells {
                    let triangle = indexes.map(point)
                    let normal = (triangle[0] - triangle[1]).cross(triangle[2] - triangle[1]).approximatelyNormalized
                    guard normal.dot(direction) < threshold else { continue }
                    addFragment(triangle, maximumPoints: maximumPoints)
                    if foundFragments.count == maximumFragments { return true }
                }
            }
        }
        return false
    }

    /// Chops a triangle by the mark's planes and adds what is left as a fragment, when there is room for its
    /// points (`R_AddMarkFragments`).
    ///
    /// - Parameters:
    ///   - triangle: The triangle's three points.
    ///   - maximumPoints: The most points the answer may hold.
    mutating func addFragment(_ triangle: [Vector3], maximumPoints: Int) {
        var polygon = triangle
        for plane in planes {
            polygon = Self.chop(polygon, behind: plane, epsilon: 0.5)
            if polygon.isEmpty { return }
        }
        if polygon.count + foundPoints.count > maximumPoints { return }
        foundFragments.append(MarkFragment(firstPoint: Int32(foundPoints.count), pointCount: Int32(polygon.count)))
        foundPoints += polygon
    }

    /// Returns the part of a polygon in front of a plane (`R_ChopPolyBehindPlane`).
    ///
    /// Points within `epsilon` of the plane count as on it. A polygon with nothing in front is gone; one with
    /// nothing behind is kept whole; one of 62 points or more is dropped, because cutting might overflow id's
    /// buffers.
    ///
    /// - Parameters:
    ///   - polygon: The polygon's points, in order.
    ///   - plane: The plane, its normal toward the side kept.
    ///   - epsilon: How far from the plane a point is still on it.
    /// - Returns: The points of what is left.
    static func chop(_ polygon: [Vector3], behind plane: Plane, epsilon: Float) -> [Vector3] {
        if polygon.count >= maximumPolygonPoints - 2 { return [] }
        enum Side {
            /// In front of the plane.
            case front

            /// Behind it.
            case back

            /// Within the epsilon of it.
            case on
        }
        var distances = polygon.map { $0.dot(plane.normal) - plane.distance }
        var sides = distances.map { $0 > epsilon ? Side.front : $0 < -epsilon ? Side.back : Side.on }
        if !sides.contains(.front) { return [] }
        if !sides.contains(.back) { return polygon }
        distances.append(distances[0])
        sides.append(sides[0])
        var kept: [Vector3] = []
        for index in polygon.indices {
            let point = polygon[index]
            if sides[index] == .on {
                kept.append(point)
                continue
            }
            if sides[index] == .front { kept.append(point) }
            if sides[index + 1] == .on || sides[index + 1] == sides[index] { continue }
            let next = polygon[(index + 1) % polygon.count]
            let gap = distances[index] - distances[index + 1]
            let fraction = gap == 0 ? 0 : distances[index] / gap
            kept.append(point + (next - point) * fraction)
        }
        return kept
    }
}
