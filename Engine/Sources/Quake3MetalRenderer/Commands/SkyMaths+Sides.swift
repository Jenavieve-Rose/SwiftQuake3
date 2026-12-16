// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

extension SkyMaths {
    /// Returns the squares of each side that the bounds reach, snapped outwards to the grid; `nil` for a side
    /// they don't reach.
    ///
    /// id snapped the bounds again for each use, which changes nothing once they are snapped.
    ///
    /// - Parameters:
    ///   - bounds: The bounds.
    ///   - side: The side.
    ///   - lowestRow: The lowest row allowed.
    /// - Returns: The squares, or `nil`.
    static func squares(_ bounds: Bounds, side: Int, lowestRow: Int = -half) -> Squares? {
        let scale = Float(half)
        let low = SIMD2<Float>(
            Float(floor(Double(bounds.minimums[side].x * scale)) / Double(half)),
            Float(floor(Double(bounds.minimums[side].y * scale)) / Double(half)))
        let high = SIMD2<Float>(
            Float(ceil(Double(bounds.maximums[side].x * scale)) / Double(half)),
            Float(ceil(Double(bounds.maximums[side].y * scale)) / Double(half)))
        guard low.x < high.x, low.y < high.y else { return nil }
        func snapped(_ value: Float, lowest: Int) -> Int {
            min(max(Int(CConversion.truncated(value * scale)), lowest), half)
        }
        return Squares(
            side: side, minimum: SIMD2(snapped(low.x, lowest: -half), snapped(low.y, lowest: lowestRow)),
            maximum: SIMD2(snapped(high.x, lowest: -half), snapped(high.y, lowest: lowestRow)))
    }

    /// Returns a point of a side of the box and its texture coordinates (`MakeSkyVec`).
    ///
    /// - Parameters:
    ///   - s: Across the side, -1 to 1.
    ///   - t: Up the side, -1 to 1.
    ///   - side: The side.
    ///   - farDistance: The view's far distance; the box's half size is this over 1.75.
    ///   - range: The least and greatest texture coordinate, which keep the image's edges from blending.
    /// - Returns: The point from the viewer, and its coordinates.
    static func point(
        s: Float, t: Float, side: Int, farDistance: Float, range: ClosedRange<Float> = 0...1
    ) -> (point: Vector3, coordinates: SIMD2<Float>) {
        let size = Float(Double(farDistance) / 1.75)
        let scaled = Vector3(s * size, t * size, size)
        let map = sideToDirection[side]
        let point = Vector3(component(scaled, map.x), component(scaled, map.y), component(scaled, map.z))
        let u = min(max(Float(Double(s + 1) * 0.5), range.lowerBound), range.upperBound)
        let v = min(max(Float(Double(t + 1) * 0.5), range.lowerBound), range.upperBound)
        return (point, SIMD2(u, Float(1.0 - Double(v))))
    }

    /// Returns the sides of the far box the bounds reach, with their points (`DrawSkyBox`).
    ///
    /// - Parameters:
    ///   - bounds: The bounds.
    ///   - farDistance: The view's far distance.
    /// - Returns: The sides, in order; draw each square of each row as two triangles.
    static func boxSides(_ bounds: Bounds, farDistance: Float) -> [BoxSide] {
        (0..<6).compactMap { side in
            guard let squares = squares(bounds, side: side) else { return nil }
            var box = BoxSide(squares: squares, points: [], coordinates: [])
            for t in squares.minimum.y...squares.maximum.y {
                for s in squares.minimum.x...squares.maximum.x {
                    let made = point(
                        s: Float(s) / Float(half), t: Float(t) / Float(half), side: side, farDistance: farDistance)
                    box.points.append(made.point)
                    box.coordinates.append(made.coordinates)
                }
            }
            return box
        }
    }

    /// Returns the cloud layer over the parts of the box the bounds reach (`R_BuildCloudData`, `FillCloudBox`).
    ///
    /// The bottom side never has clouds.
    ///
    /// - Parameters:
    ///   - bounds: The bounds.
    ///   - farDistance: The view's far distance.
    ///   - coordinates: The dome's texture coordinates from ``cloudCoordinates(height:)``.
    ///   - stageCount: The material's stages, each of which added the points again.
    /// - Returns: The points and triangles.
    static func clouds(
        _ bounds: Bounds, farDistance: Float, coordinates: [[SIMD2<Float>]], stageCount: Int
    ) -> Clouds {
        var clouds = Clouds()
        for stage in 0..<stageCount {
            for side in 0..<5 {
                guard let squares = squares(bounds, side: side) else { continue }
                let start = UInt32(clouds.points.count)
                for t in squares.minimum.y...squares.maximum.y {
                    for s in squares.minimum.x...squares.maximum.x {
                        let made = point(
                            s: Float(s) / Float(half), t: Float(t) / Float(half), side: side, farDistance: farDistance)
                        clouds.points.append(made.point)
                        clouds.coordinates.append(coordinates[side][(t + half) * gridSize + s + half])
                    }
                }
                guard stage == 0 else { continue }
                let width = UInt32(squares.maximum.x - squares.minimum.x + 1)
                let height = UInt32(squares.maximum.y - squares.minimum.y + 1)
                for row in 0..<height - 1 {
                    for column in 0..<width - 1 {
                        let corner = start + column + row * width
                        clouds.indexes += [
                            corner, corner + width, corner + 1, corner + width, corner + 1 + width, corner + 1,
                        ]
                    }
                }
            }
        }
        return clouds
    }

    /// Returns the texture coordinates of the cloud dome at each point of each side's grid (`R_InitSkyTexCoords`).
    ///
    /// The dome is a sphere of radius 4,096 whose top is `height` above the viewer; each grid point's direction
    /// meets it, and the coordinates are the arc cosines of the meeting point's direction's first two components.
    ///
    /// - Parameter height: The clouds' height.
    /// - Returns: For each side, the coordinates of its grid's points, row by row.
    static func cloudCoordinates(height: Float) -> [[SIMD2<Float>]] {
        let radius: Float = 4096
        return (0..<6).map { side in
            var table: [SIMD2<Float>] = []
            for t in 0...subdivisions {
                for s in 0...subdivisions {
                    let v = point(
                        s: Float(s - half) / Float(half), t: Float(t - half) / Float(half), side: side,
                        farDistance: 1024
                    ).point
                    let x2 = v.x * v.x
                    let y2 = v.y * v.y
                    let z2 = v.z * v.z
                    var inside = z2 * (radius * radius)
                    inside = inside + 2 * x2 * radius * height
                    inside = inside + x2 * (height * height)
                    inside = inside + 2 * y2 * radius * height
                    inside = inside + y2 * (height * height)
                    inside = inside + 2 * z2 * radius * height
                    inside = inside + z2 * (height * height)
                    let first = 1 / (2 * v.dot(v))
                    let second = Double(-2 * v.z * radius) + 2 * sqrt(Double(inside))
                    let along = Float(Double(first) * second)
                    var meeting = v * along
                    meeting.z += radius
                    meeting.normalize()
                    table.append(SIMD2(arcCosine(meeting.x), arcCosine(meeting.y)))
                }
            }
            return table
        }
    }

    /// Returns the arc cosine in double, kept as a float (`Q_acos`, `q_math.c`).
    ///
    /// - Parameter value: The cosine.
    /// - Returns: The angle in radians.
    private static func arcCosine(_ value: Float) -> Float {
        let angle = acos(Double(value))
        return angle > Double.pi || angle < -Double.pi ? Float(Double.pi) : Float(angle)
    }
}
