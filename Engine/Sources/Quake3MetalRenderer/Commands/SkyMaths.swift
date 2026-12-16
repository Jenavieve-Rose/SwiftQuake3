// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The sky's geometry: which parts of the sky box a view sees, the box's sides and the cloud layer (`tr_sky.c`).
///
/// A batch of sky triangles is not drawn as it is. Its points, seen from the viewer, are clipped against the six
/// sides of a box around the viewer (``bounds(of:)``), and each side keeps the square of its 8 × 8 grid that they
/// cover. The far box is drawn on those squares with the material's six images (``boxSides(_:farDistance:)``),
/// and the cloud layer's points (``clouds(_:farDistance:coordinates:stageCount:)``) are drawn with the material's
/// stages, their texture coordinates taken from a dome ``cloudCoordinates(height:)`` works out once per height.
/// Every step rounds as id's did, so the results are id's bit for bit.
///
/// ```swift
/// let bounds = SkyMaths.bounds(of: batchPoints.map { $0 - viewOrigin })
/// let clouds = SkyMaths.clouds(bounds, farDistance: far, coordinates: table, stageCount: 2)
/// ```
enum SkyMaths {
    /// The squares along each edge of a side (`SKY_SUBDIVISIONS`).
    static let subdivisions = 8

    /// Half of ``subdivisions`` (`HALF_SKY_SUBDIVISIONS`).
    static let half = 4

    /// The points along each edge of a side's grid.
    static let gridSize = subdivisions + 1

    /// The clip planes' normals, through the box's edges (`sky_clip`).
    private static let clipNormals: [Vector3] = [
        [1, 1, 0], [1, -1, 0], [0, -1, 1], [0, 1, 1], [1, 0, 1], [-1, 0, 1],
    ]

    /// For each side, the component of a direction that is *s*, *t* and the distance, 1-based, negative for minus
    /// (`vec_to_st`).
    private static let directionToSide: [SIMD3<Int>] = [
        [-2, 3, 1], [2, 3, -1], [1, 3, 2], [-1, 3, -2], [-2, -1, 3], [-2, 1, -3],
    ]

    /// For each side, the point's components from *s*, *t* and the box's size, 1-based, negative for minus
    /// (`st_to_vec`).
    static let sideToDirection: [SIMD3<Int>] = [
        [3, -1, 2], [-3, 1, 2], [1, 3, 2], [-1, -3, 2], [-2, -1, 3], [2, -1, -3],
    ]

    /// The image of each side among the material's six, right, back, left, front, up and down (`sky_texorder`).
    static let imageOrder = [0, 2, 1, 3, 4, 5]

    /// The part of each side of the box a view sees, in *s* and *t* from -1 to 1 (`sky_mins`, `sky_maxs`).
    struct Bounds: Equatable {
        /// Each side's least *s* and *t*; 9999 for a side nothing reached.
        var minimums = [SIMD2<Float>](repeating: SIMD2(repeating: 9999), count: 6)

        /// Each side's greatest *s* and *t*; -9999 for a side nothing reached.
        var maximums = [SIMD2<Float>](repeating: SIMD2(repeating: -9999), count: 6)
    }

    /// One side's grid squares that are drawn, as subdivision numbers from -4 to 4.
    struct Squares: Equatable {
        /// The side, 0 to 5.
        var side: Int

        /// The first column and row.
        var minimum: SIMD2<Int>

        /// The last column and row.
        var maximum: SIMD2<Int>
    }

    /// One side of the far box: its grid squares and their points.
    struct BoxSide: Equatable {
        /// The squares drawn.
        var squares: Squares

        /// The points from the viewer, row by row from ``Squares/minimum`` to ``Squares/maximum``.
        var points: [Vector3]

        /// The texture coordinates of the points, in the same order.
        var coordinates: [SIMD2<Float>]
    }

    /// The cloud layer's points and triangles, ready for the material's stages.
    struct Clouds: Equatable {
        /// The points from the viewer, side after side; once again for each stage after the first, as id added
        /// them.
        var points: [Vector3] = []

        /// The points' texture coordinates.
        var coordinates: [SIMD2<Float>] = []

        /// Three indexes into ``points`` for each triangle, made for the first stage's points alone.
        var indexes: [UInt32] = []
    }

    // MARK: Clipping

    /// Returns the parts of the box that triangles cover (`RB_ClipSkyPolygons`).
    ///
    /// - Parameter points: Three points for each triangle, from the viewer.
    /// - Returns: The bounds of each side.
    static func bounds(of points: [Vector3]) -> Bounds {
        var bounds = Bounds()
        for start in stride(from: 0, to: points.count - 2, by: 3) {
            clip(Array(points[start..<start + 3]), stage: 0, into: &bounds)
        }
        return bounds
    }

    /// Clips a polygon against the planes from `stage` on and adds what is left to the bounds (`ClipSkyPolygon`).
    ///
    /// - Parameters:
    ///   - polygon: The polygon's points.
    ///   - stage: The first plane to clip against, 6 when they are all done.
    ///   - bounds: The bounds, widened by what is left.
    private static func clip(_ polygon: [Vector3], stage: Int, into bounds: inout Bounds) {
        if stage == 6 {
            add(polygon, to: &bounds)
            return
        }
        let normal = clipNormals[stage]
        let epsilon: Float = 0.1
        var distances = polygon.map { $0.dot(normal) }
        var sides = distances.map { $0 > epsilon ? 0 : $0 < -epsilon ? 1 : 2 }
        guard sides.contains(0), sides.contains(1) else {
            clip(polygon, stage: stage + 1, into: &bounds)
            return
        }
        distances.append(distances[0])
        sides.append(sides[0])
        let points = polygon + [polygon[0]]
        var front: [Vector3] = []
        var back: [Vector3] = []
        for index in polygon.indices {
            let point = points[index]
            if sides[index] != 1 { front.append(point) }
            if sides[index] != 0 { back.append(point) }
            if sides[index] == 2 || sides[index + 1] == 2 || sides[index + 1] == sides[index] { continue }
            let fraction = distances[index] / (distances[index] - distances[index + 1])
            let next = points[index + 1]
            let split = Vector3(
                point.x + fraction * (next.x - point.x), point.y + fraction * (next.y - point.y),
                point.z + fraction * (next.z - point.z))
            front.append(split)
            back.append(split)
        }
        clip(front, stage: stage + 1, into: &bounds)
        clip(back, stage: stage + 1, into: &bounds)
    }

    /// Projects a clipped polygon onto the side its points' sum faces, and widens that side's bounds
    /// (`AddSkyPolygon`).
    ///
    /// - Parameters:
    ///   - polygon: The polygon's points.
    ///   - bounds: The bounds.
    private static func add(_ polygon: [Vector3], to bounds: inout Bounds) {
        var sum = Vector3.zero
        for point in polygon { sum = point + sum }
        let size = Vector3(abs(sum.x), abs(sum.y), abs(sum.z))
        let side: Int
        if size.x > size.y && size.x > size.z {
            side = sum.x < 0 ? 1 : 0
        } else if size.y > size.z && size.y > size.x {
            side = sum.y < 0 ? 3 : 2
        } else {
            side = sum.z < 0 ? 5 : 4
        }
        let map = directionToSide[side]
        for point in polygon {
            let distance = component(point, map.z)
            if distance < 0.001 { continue }
            let s = component(point, map.x) / distance
            let t = component(point, map.y) / distance
            bounds.minimums[side] = SIMD2(min(s, bounds.minimums[side].x), min(t, bounds.minimums[side].y))
            bounds.maximums[side] = SIMD2(max(s, bounds.maximums[side].x), max(t, bounds.maximums[side].y))
        }
    }

    /// Returns a point's component named 1-based, negated when the name is negative.
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - name: 1, 2 or 3, or their negatives.
    /// - Returns: The component.
    static func component(_ point: Vector3, _ name: Int) -> Float {
        name > 0 ? point[name - 1] : -point[-name - 1]
    }
}
