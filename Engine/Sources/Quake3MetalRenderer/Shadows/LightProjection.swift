// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import simd

/// The six views from a dynamic light that its shadow maps are drawn with, one for each face of a cube (doc D-21).
///
/// A light shines every way, so its shadows need a map in six directions: along +x, -x, +y, -y, +z and -z, in that
/// order. Each face is a perspective view of a little more than 90 degrees, so a direction near a face's edge still
/// samples inside it: the map keeps one texel of margin on each side at ``ShadowMaps/lightResolution`` texels.
/// Depth is Metal's perspective depth from ``near`` to the light's radius; points beyond the radius are lit by
/// nothing, so they need no shadow.
///
/// The same matrices draw the maps and read them: ``face(of:)`` picks the face a direction falls on, and
/// ``mapPlace(of:)`` gives the texel and the depth to compare a point with.
///
/// ```swift
/// let projection = LightProjection(origin: light.origin, radius: light.radius)
/// let (face, place) = projection.mapPlace(of: point)
/// ```
public struct LightProjection: Equatable, Sendable {
    /// The distance from the light at which every face's depth is 0, in world units.
    public static let near: Float = 1

    /// The light's position, in world units.
    public let origin: Vector3

    /// The distance at which every face's depth is 1: the light's radius, in world units.
    public let radius: Float

    /// The matrices from world space to each face's clip space, in face order.
    public let faces: [simd_float4x4]

    /// The axes of the faces: the direction each looks along, then the axes clip x and y follow.
    static let axes: [(forward: Vector3, right: Vector3, up: Vector3)] = [
        (Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)),
        (Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1)),
        (Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)),
        (Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)),
        (Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)),
        (Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)),
    ]

    /// Creates the six views of a light.
    ///
    /// - Parameters:
    ///   - origin: The light's position, in world units.
    ///   - radius: How far it reaches, in world units; anything under twice ``near`` is taken as twice ``near``.
    public init(origin: Vector3, radius: Float) {
        self.origin = origin
        self.radius = max(radius, Self.near * 2)
        let far = self.radius
        let depthScale = far / (far - Self.near)
        // A little over 90 degrees: one texel of margin at each edge.
        let resolution = Float(ShadowMaps.lightResolution)
        let widen = (resolution - 2) / resolution
        faces = Self.axes.map { axes in
            let right = axes.right * widen
            let up = axes.up * widen
            let rows = [
                SIMD4(right, -right.dot(origin)), SIMD4(up, -up.dot(origin)),
                SIMD4(axes.forward * depthScale, -axes.forward.dot(origin) * depthScale - Self.near * depthScale),
                SIMD4(axes.forward, -axes.forward.dot(origin)),
            ]
            return simd_float4x4(rows: rows)
        }
    }

    /// Returns the face a direction from the light falls on: the one along its largest component.
    ///
    /// Ties go to the earlier face, x before y before z.
    ///
    /// ```swift
    /// LightProjection.face(of: Vector3(0.2, -3, 1))  // 3, the -y face
    /// ```
    ///
    /// - Parameter direction: The direction, not zero.
    /// - Returns: The face's number, 0 to 5.
    public static func face(of direction: Vector3) -> Int {
        let size = simd_abs(direction)
        if size.x >= size.y, size.x >= size.z { return direction.x >= 0 ? 0 : 1 }
        if size.y >= size.z { return direction.y >= 0 ? 2 : 3 }
        return direction.z >= 0 ? 4 : 5
    }

    /// Returns the face a point falls on, and its place in that face's map.
    ///
    /// - Parameter point: The point, in world units, not at the light's origin.
    /// - Returns: The face's number, and the point's texel coordinates from 0 to 1, top-left first, and depth.
    public func mapPlace(of point: Vector3) -> (face: Int, place: SIMD3<Float>) {
        let face = Self.face(of: point - origin)
        let clip = faces[face] * SIMD4(point, 1)
        let projected = SIMD3(clip.x, clip.y, clip.z) / clip.w
        return (face, SIMD3(projected.x * 0.5 + 0.5, 0.5 - projected.y * 0.5, projected.z))
    }
}
