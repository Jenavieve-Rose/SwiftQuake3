// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_marks.c`.

import Quake3Assets
import Quake3Foundation
import Quake3Game

/// The pieces of the world's surfaces that a mark, such as a bullet hole or a scorch, falls on (`tr_marks.c`).
///
/// The client game describes a mark as a polygon a little off a wall and a projection into it. The projector
/// makes the volume the polygon sweeps along the projection, bounded by one plane through each edge, a far
/// plane 32 units past the polygon and a near one 20 units before it. It walks the world's nodes for the
/// surfaces that box touches, and chops every face and curve triangle that faces the projection by those
/// planes. What is left of each is a fragment; the client game turns them into mark polygons.
///
/// Faces at a sharp angle to the projection, triangle soups and surfaces whose material has `noimpact`,
/// `nomarks` or fog take no marks. At most 64 surfaces are looked at, and curves are taken at their finest
/// level, as in id.
///
/// ```swift
/// var projector = MarkProjector(world: world, materials: materials)
/// let (points, fragments) = projector.fragments(
///     of: corners, projection: normal * -20, maximumPoints: 384, maximumFragments: 128)
/// ```
struct MarkProjector {
    /// The most points a polygon being chopped may have (`MAX_VERTS_ON_POLY`).
    static let maximumPolygonPoints = 64

    /// The most surfaces one mark looks at.
    static let maximumSurfaces = 64

    /// The world the marks fall on.
    let world: RenderWorld

    /// The registry, for the surfaces' flags.
    let materials: MaterialRegistry

    /// The planes that bound the mark's volume, facing in: the edges', then the far and near ones.
    var planes: [Plane] = []

    /// The points of the fragments found so far.
    var foundPoints: [Vector3] = []

    /// The fragments found so far.
    var foundFragments: [MarkFragment] = []

    /// Creates a projector for a world.
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - materials: The registry holding its materials.
    init(world: RenderWorld, materials: MaterialRegistry) {
        self.world = world
        self.materials = materials
    }

    /// Returns the fragments of a mark and their points (`R_MarkFragments`).
    ///
    /// - Parameters:
    ///   - corners: The mark's polygon; only the first 64 corners bound it.
    ///   - projection: The direction the mark is pressed in, its length how deep.
    ///   - maximumPoints: The most points the answer may hold; a fragment that would pass it is left out.
    ///   - maximumFragments: The most fragments the answer may hold; the search stops on reaching it.
    /// - Returns: Every fragment's points, in order, and the fragments, which index into them.
    mutating func fragments(
        of corners: [Vector3], projection: Vector3, maximumPoints: Int, maximumFragments: Int
    ) -> (points: [Vector3], fragments: [MarkFragment]) {
        foundPoints = []
        foundFragments = []
        guard !corners.isEmpty, maximumFragments > 0 else { return ([], []) }
        let direction = projection.normalized
        var low = Vector3(repeating: 99_999)
        var high = Vector3(repeating: -99_999)
        func include(_ point: Vector3) {
            for axis in 0..<3 {
                if point[axis] < low[axis] { low[axis] = point[axis] }
                if point[axis] > high[axis] { high[axis] = point[axis] }
            }
        }
        for corner in corners {
            include(corner)
            include(corner + projection)
            // Reach the leaves in front of the surface hit too.
            include(corner + direction * -20)
        }
        let polygon = Array(corners.prefix(Self.maximumPolygonPoints))
        planes = polygon.indices.map { index in
            let edge = polygon[(index + 1) % polygon.count] - polygon[index]
            let normal = edge.cross(polygon[index] - (polygon[index] + projection)).approximatelyNormalized
            return Plane(normal: normal, distance: normal.dot(polygon[index]))
        }
        planes.append(Plane(normal: direction, distance: direction.dot(polygon[0]) - 32))
        let back = -direction
        planes.append(Plane(normal: back, distance: back.dot(polygon[0]) - 20))
        let box = Bounds(minimum: low, maximum: high)
        for surface in surfaces(in: box, direction: direction) {
            switch world.surfaces[surface].shape {
            case .grid(let grid):
                if addFragments(
                    of: grid, direction: direction, maximumPoints: maximumPoints, maximumFragments: maximumFragments)
                {
                    return (foundPoints, foundFragments)
                }
            case .face(let face):
                if face.plane.normal.dot(direction) > -0.5 { continue }
                for first in stride(from: 0, to: face.indexes.count - 2, by: 3) {
                    let triangle = (0..<3).map {
                        face.vertices[Int(face.indexes[first + $0])].position + face.plane.normal * 0
                    }
                    addFragment(triangle, maximumPoints: maximumPoints)
                    if foundFragments.count == maximumFragments { return (foundPoints, foundFragments) }
                }
            default:
                continue
            }
        }
        return (foundPoints, foundFragments)
    }
}
