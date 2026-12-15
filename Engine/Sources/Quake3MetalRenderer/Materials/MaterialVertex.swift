// SPDX-License-Identifier: GPL-2.0-or-later
public import simd

/// One vertex of a material stage with its colour and texture coordinates worked out, laid out as `MaterialVertex`
/// in `Shaders/Material.metal` (`tess.svars`, `tr_local.h`).
///
/// The stage maths fill them for each stage of a surface; `materialVertex` reads them by index. The layout is
/// 48 bytes: the position at 0, the first texture's coordinates at 16, the second's at 24 and the colour at 32.
///
/// ```swift
/// let corner = MaterialVertex(position: SIMD3(0, 0, 0.5), colour: SIMD4(1, 1, 1, 1))
/// ```
public struct MaterialVertex: Equatable, BitwiseCopyable, Sendable {
    /// The position in world units, with *w* set to 1.
    public var position: SIMD4<Float>

    /// The first texture's coordinates: *s* across, *t* down.
    public var texture0: SIMD2<Float>

    /// The second texture's coordinates, used only when the stage has a second texture.
    public var texture1: SIMD2<Float>

    /// The colour and alpha, each 0 to 1.
    public var colour: SIMD4<Float>

    /// Creates a vertex.
    ///
    /// - Parameters:
    ///   - position: The position in world units.
    ///   - texture0: The first texture's coordinates.
    ///   - texture1: The second texture's coordinates.
    ///   - colour: The colour and alpha, each 0 to 1.
    public init(
        position: SIMD3<Float>, texture0: SIMD2<Float> = .zero, texture1: SIMD2<Float> = .zero,
        colour: SIMD4<Float>
    ) {
        self.position = SIMD4(position, 1)
        self.texture0 = texture0
        self.texture1 = texture1
        self.colour = colour
    }
}

/// What every vertex of a material draw shares, laid out as `MaterialUniforms` in `Shaders/Material.metal`.
///
/// One matrix, 64 bytes at offset 0, 16-byte aligned.
///
/// ```swift
/// let uniforms = MaterialUniforms(clipFromWorld: matrix_identity_float4x4)
/// ```
public struct MaterialUniforms: BitwiseCopyable, Sendable {
    /// The matrix from world space to clip space.
    public var clipFromWorld: simd_float4x4

    /// Creates the uniforms.
    ///
    /// - Parameter clipFromWorld: The matrix from world space to clip space.
    public init(clipFromWorld: simd_float4x4) { self.clipFromWorld = clipFromWorld }
}
