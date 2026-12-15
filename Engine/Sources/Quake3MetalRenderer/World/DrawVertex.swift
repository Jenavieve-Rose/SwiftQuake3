// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A vertex of a world surface as the renderer keeps it (`drawVert_t`, `qfiles.h`).
///
/// The colour is already shifted for overbright bits (`R_ColorShiftLightingBytes`, `tr_bsp.c`). Patches are
/// subdivided in these (`tr_curve.c`), and every surface's are copied into a frame's batches as ``SurfaceVertex``.
///
/// ```swift
/// let middle = DrawVertex.midpoint(of: first, and: second)
/// ```
public struct DrawVertex: Equatable, Sendable {
    /// Where the vertex is.
    public var position: Vector3

    /// The texture coordinates.
    public var texture: SIMD2<Float>

    /// The lightmap coordinates.
    public var lightmap: SIMD2<Float>

    /// The direction the surface faces there.
    public var normal: Vector3

    /// Red, green, blue and alpha.
    public var colour: SIMD4<UInt8>

    /// A vertex with every value zero.
    public static let zero = DrawVertex(
        position: .zero, texture: .zero, lightmap: .zero, normal: .zero, colour: .zero)

    /// Creates a vertex.
    ///
    /// - Parameters:
    ///   - position: Where it is.
    ///   - texture: The texture coordinates.
    ///   - lightmap: The lightmap coordinates.
    ///   - normal: The direction the surface faces.
    ///   - colour: Red, green, blue and alpha.
    public init(
        position: Vector3, texture: SIMD2<Float>, lightmap: SIMD2<Float>, normal: Vector3, colour: SIMD4<UInt8>
    ) {
        self.position = position
        self.texture = texture
        self.lightmap = lightmap
        self.normal = normal
        self.colour = colour
    }

    /// Returns the vertex halfway between two, normal excepted (`LerpDrawVert`, `tr_curve.c`).
    ///
    /// The normal is left zero: patches work normals out after subdividing. Colours are halved as integers.
    ///
    /// - Parameters:
    ///   - first: One vertex.
    ///   - second: The other.
    /// - Returns: The midpoint.
    static func midpoint(of first: DrawVertex, and second: DrawVertex) -> DrawVertex {
        let red = (UInt16(first.colour.x) + UInt16(second.colour.x)) >> 1
        let green = (UInt16(first.colour.y) + UInt16(second.colour.y)) >> 1
        let blue = (UInt16(first.colour.z) + UInt16(second.colour.z)) >> 1
        let alpha = (UInt16(first.colour.w) + UInt16(second.colour.w)) >> 1
        return DrawVertex(
            position: 0.5 * (first.position + second.position), texture: 0.5 * (first.texture + second.texture),
            lightmap: 0.5 * (first.lightmap + second.lightmap), normal: .zero,
            colour: SIMD4(UInt8(red), UInt8(green), UInt8(blue), UInt8(alpha)))
    }

    /// The vertex as the stage kernel reads it.
    var surfaceVertex: SurfaceVertex {
        SurfaceVertex(position: position, normal: normal, texture: texture, lightmap: lightmap, colour: colour)
    }
}

extension Vector3 {
    /// Returns the vector made unit length, or zero when it has no length (`VectorNormalize2`, `q_math.c`).
    ///
    /// - Returns: The direction, and the original length.
    func normalizedWithLength() -> (direction: Vector3, length: Float) {
        let length = dot(self).squareRoot()
        guard length != 0 else { return (.zero, 0) }
        return (self * (1 / length), length)
    }
}
