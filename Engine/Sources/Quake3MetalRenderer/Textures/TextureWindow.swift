// SPDX-License-Identifier: GPL-2.0-or-later

/// Where a texture lies in the texture it is drawn from, laid out as `TextureWindow` in `Shaders/ShaderTypes.h`.
///
/// The material fragment stage clamps a texture's coordinates to ``bounds``, then scales and moves them by
/// ``transform``. A lightmap packed into an atlas page (``LightmapAtlas``) clamps to its own texel centres, which
/// gives what clamping to the edge of a texture of its own gave, so no neighbour bleeds in.
///
/// ```swift
/// let window = TextureWindow(cell: SIMD2(1, 0), across: 4, side: 128)
/// window.transform  // (0.25, 0.25, 0.25, 0)
/// ```
public struct TextureWindow: BitwiseCopyable, Equatable, Sendable {
    /// The scale (x, y) and the offset (z, w) taking the texture's coordinates into the page's.
    public var transform: SIMD4<Float>

    /// The lowest (x, y) and highest (z, w) coordinates, in the texture's own space.
    public var bounds: SIMD4<Float>

    /// The window of a texture of its own: no clamp, no scale and no offset.
    public static let identity = TextureWindow(
        transform: SIMD4(1, 1, 0, 0),
        bounds: SIMD4(
            -.greatestFiniteMagnitude, -.greatestFiniteMagnitude, .greatestFiniteMagnitude,
            .greatestFiniteMagnitude))

    /// Creates a window from its transform and bounds.
    ///
    /// - Parameters:
    ///   - transform: The scale (x, y) and offset (z, w).
    ///   - bounds: The lowest (x, y) and highest (z, w) coordinates.
    public init(transform: SIMD4<Float>, bounds: SIMD4<Float>) {
        self.transform = transform
        self.bounds = bounds
    }

    /// Creates the window of a square texture in one cell of a square page of equal cells.
    ///
    /// Every number is a power of two or a multiple of one, so the scale and offset are exact.
    ///
    /// - Parameters:
    ///   - cell: The cell's column and row, from the top left.
    ///   - across: The number of cells along each side of the page, a power of two.
    ///   - side: The texture's width and height in texels.
    public init(cell: SIMD2<Int>, across: Int, side: Int) {
        let scale = 1 / Float(across)
        let half = 0.5 / Float(side)
        transform = SIMD4(scale, scale, Float(cell.x) * scale, Float(cell.y) * scale)
        bounds = SIMD4(half, half, 1 - half, 1 - half)
    }
}
