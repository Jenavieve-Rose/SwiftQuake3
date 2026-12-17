// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import simd

/// The view from the sun that a shadow map of the sun is drawn with: a parallel projection along its light (doc D-21).
///
/// The sun is far away, so its light is parallel: a point is in shadow when something lies between it and the sun
/// along the sun's direction. The projection looks down that direction. Its x and y follow two axes across the light
/// (``right`` and ``up``), and its depth runs from 0, nearest the sun, to 1, farthest from it. Clip space is Metal's:
/// x and y from -1 to 1 with y up, depth from 0 to 1, so a point's texel in the map is at
/// `(x * 0.5 + 0.5, 0.5 - y * 0.5)`.
///
/// ``ShadowMaps`` keeps two: ``world(direction:bounds:)`` covers the whole map for the static map, drawn once;
/// ``around(_:direction:extent:resolution:depthFrom:)`` covers a square around the viewer for the map of moving
/// things, drawn each frame.
///
/// ```swift
/// let projection = SunProjection.world(direction: sun.direction, bounds: casters.bounds)
/// let clip = projection.clipFromWorld * SIMD4(point, 1)
/// ```
public struct SunProjection: Equatable, Sendable {
    /// The matrix from world space to the shadow map's clip space.
    public let clipFromWorld: simd_float4x4

    /// The direction towards the sun, of unit length.
    public let direction: Vector3

    /// The axis across the light that clip x follows, of unit length.
    public let right: Vector3

    /// The axis across the light that clip y follows, of unit length.
    public let up: Vector3

    /// The lowest and highest distance along ``direction`` that depth 1 and 0 stand for, in world units.
    public let heights: ClosedRange<Float>

    /// Returns the projection that covers a box seen from the sun, for the static shadow map.
    ///
    /// The box is padded by 8 units on every side, so that the outermost surfaces aren't on the map's edge.
    ///
    /// - Parameters:
    ///   - direction: The direction towards the sun; it need not be of unit length, but mustn't be zero.
    ///   - bounds: The box around everything the map shows, in world units.
    /// - Returns: The projection.
    public static func world(direction: Vector3, bounds: Bounds) -> SunProjection {
        let (forward, right, up) = axes(towards: direction)
        let padding = Vector3(repeating: 8)
        let box = Bounds(minimum: bounds.minimum - padding, maximum: bounds.maximum + padding)
        var lower = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var upper = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for corner in 0..<8 {
            let point = Vector3(
                corner & 1 == 0 ? box.minimum.x : box.maximum.x, corner & 2 == 0 ? box.minimum.y : box.maximum.y,
                corner & 4 == 0 ? box.minimum.z : box.maximum.z)
            let light = SIMD3(point.dot(right), point.dot(up), point.dot(forward))
            lower = simd_min(lower, light)
            upper = simd_max(upper, light)
        }
        let across = (lower: SIMD2(lower.x, lower.y), upper: SIMD2(upper.x, upper.y))
        return SunProjection(
            forward: forward, right: right, up: up, centre: (across.lower + across.upper) / 2,
            halfSize: (across.upper - across.lower) / 2, heights: lower.z...upper.z)
    }

    /// Returns a projection that covers a square around a point, for the shadow map of moving things.
    ///
    /// The square's centre is snapped to whole texels of a map of `resolution` texels a side, so that the shadows of
    /// things that stand still don't shimmer as the viewer moves. Depth is taken from `world`, so that both maps
    /// measure the same heights.
    ///
    /// - Parameters:
    ///   - point: The point to centre on, usually the viewer's origin, in world units.
    ///   - direction: The direction towards the sun.
    ///   - extent: The length of the square's side, in world units.
    ///   - resolution: The map's texels a side.
    ///   - world: The static map's projection, whose heights this one uses.
    /// - Returns: The projection.
    public static func around(
        _ point: Vector3, direction: Vector3, extent: Float, resolution: Int, depthFrom world: SunProjection
    ) -> SunProjection {
        let (forward, right, up) = axes(towards: direction)
        let texel = extent / Float(max(resolution, 1))
        let centre = (SIMD2(point.dot(right), point.dot(up)) / texel).rounded(.toNearestOrEven) * texel
        return SunProjection(
            forward: forward, right: right, up: up, centre: centre, halfSize: SIMD2(repeating: extent / 2),
            heights: world.heights)
    }

    /// Returns a point's place in the map: its texel coordinates from 0 to 1, top-left first, and its depth.
    ///
    /// ```swift
    /// let place = projection.mapPlace(of: point)
    /// let isLit = place.z <= depth(at: place.xy)
    /// ```
    ///
    /// - Parameter point: The point, in world units.
    /// - Returns: The x and y texel coordinates and the depth, from 0 nearest the sun to 1.
    public func mapPlace(of point: Vector3) -> SIMD3<Float> {
        let clip = clipFromWorld * SIMD4(point, 1)
        return SIMD3(clip.x * 0.5 + 0.5, 0.5 - clip.y * 0.5, clip.z)
    }

    /// Creates a projection from its axes and its extent in the light's space.
    ///
    /// - Parameters:
    ///   - forward: The direction towards the sun.
    ///   - right: The axis clip x follows.
    ///   - up: The axis clip y follows.
    ///   - centre: The point across the light that is at the map's centre.
    ///   - halfSize: Half the map's width and height, in world units.
    ///   - heights: The distances along `forward` that depth 1 and 0 stand for.
    private init(
        forward: Vector3, right: Vector3, up: Vector3, centre: SIMD2<Float>, halfSize: SIMD2<Float>,
        heights: ClosedRange<Float>
    ) {
        let depthScale = 1 / max(heights.upperBound - heights.lowerBound, 1)
        let size = simd_max(halfSize, SIMD2(repeating: 1))
        let rows = (
            SIMD4(right / size.x, -centre.x / size.x), SIMD4(up / size.y, -centre.y / size.y),
            SIMD4(-forward * depthScale, heights.upperBound * depthScale), SIMD4<Float>(0, 0, 0, 1)
        )
        clipFromWorld = simd_float4x4(rows: [rows.0, rows.1, rows.2, rows.3])
        direction = forward
        self.right = right
        self.up = up
        self.heights = heights
    }

    /// Returns the direction towards the sun and two axes across it, each of unit length.
    ///
    /// The axes and the direction form a right-handed set: `right × up` is `forward`.
    ///
    /// - Parameter direction: The direction towards the sun, not zero.
    /// - Returns: The direction and the two axes.
    private static func axes(towards direction: Vector3) -> (forward: Vector3, right: Vector3, up: Vector3) {
        let forward = simd_normalize(direction)
        // World up, unless the sun is overhead, when world x serves.
        let hint = abs(forward.z) > 0.99 ? Vector3(1, 0, 0) : Vector3(0, 0, 1)
        let right = simd_normalize(simd_cross(hint, forward))
        return (forward, right, simd_cross(forward, right))
    }
}
