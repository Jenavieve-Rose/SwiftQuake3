// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import simd

extension FroxelReference {
    /// How much optical depth the fogs' own colours count for against the grid's opacity when a surface's fog
    /// colour is worked out (`volumeColourWeight` in `MaterialVolume.metal`).
    ///
    /// Where the grid gathered plenty of fog the grid's colour wins; where it holds next to none, as before a
    /// pool's first slice or where the pixel's ray clips a box's corner between froxel centres, the fogs' colours
    /// take over, so a thin fog never shows the grid's black.
    public static let colourWeight: Float = 0.01

    /// Returns where a pixel reads the integrated grid, in the grid's normalised texture coordinates.
    ///
    /// The grid holds what was gathered by the end of each slice, so slice `n`'s texel centre is at slice
    /// coordinate `n + 1`; a pixel nearer than the end of slice 0 reads slice 0, which `surfaceFog` then scales by
    /// how far into it the pixel is.
    ///
    /// ```swift
    /// let place = FroxelReference.gridCoordinates(screen: [0, 0], depth: 200, uniforms: uniforms)
    /// ```
    ///
    /// - Parameters:
    ///   - screen: The pixel's place on the screen in normalised device coordinates, -1 to 1, y up.
    ///   - depth: The pixel's depth along the view's forward axis (clip w), in world units.
    ///   - uniforms: The frame's uniforms, with the view.
    /// - Returns: The coordinates, each 0 to 1: across, down and into the grid.
    public static func gridCoordinates(screen: SIMD2<Float>, depth: Float, uniforms: FroxelUniforms) -> SIMD3<Float> {
        let count = Float(FroxelGrid.depth)
        let slice = FroxelGrid.slice(ofDepth: depth, near: uniforms.origin.w, far: uniforms.forward.w)
        return SIMD3(screen.x * 0.5 + 0.5, 0.5 - screen.y * 0.5, max(slice - 0.5, 0.5) / count)
    }

    /// Returns the fog between the viewer and a pixel, as `materialVolumeFragment` works it out: its colour in rgb
    /// and its opacity in w.
    ///
    /// The opacity is exact, as id's: the pixel's ray from the viewer is cut against each fog box (the haze counts
    /// its whole length), the optical depths are summed and id's curve (``FogVolumeMaths/opacity(of:)``) is taken
    /// of the sum. The colour is the grid's mean, the light it gathered over its opacity up to the pixel, blended
    /// with the fogs' colours weighted by their share of the ray (``colourWeight``).
    ///
    /// ```swift
    /// let fog = FroxelReference.surfaceFog(
    ///     screen: [0, 0], depth: 200, uniforms: uniforms, fogs: fogs, gathered: .zero)
    /// ```
    ///
    /// - Parameters:
    ///   - screen: The pixel's place on the screen in normalised device coordinates, -1 to 1, y up.
    ///   - depth: The pixel's depth along the view's forward axis (clip w), in world units.
    ///   - uniforms: The frame's uniforms, with the view.
    ///   - fogs: The fogs, ``FroxelUniforms/counts`` x of them.
    ///   - gathered: The integrated grid's value at ``gridCoordinates(screen:depth:uniforms:)``, filtered.
    /// - Returns: The colour and the opacity; zero where the ray crosses no fog.
    public static func surfaceFog(
        screen: SIMD2<Float>, depth: Float, uniforms: FroxelUniforms, fogs: [FroxelFog], gathered: SIMD4<Float>
    ) -> SIMD4<Float> {
        let eye = uniforms.origin.xyz
        let ray =
            uniforms.forward.xyz - uniforms.left.xyz * (screen.x * uniforms.left.w)
            + uniforms.up.xyz * (screen.y * uniforms.up.w)
        let point = eye + ray * depth
        var optical: Float = 0
        var coloured = SIMD3<Float>.zero
        for fog in fogs.prefix(Int(uniforms.counts.x)) {
            let box = Bounds(minimum: fog.minimum.xyz, maximum: fog.maximum.xyz)
            let inside =
                fog.colour.w != 0 ? FogVolumeMaths.lengthInside(box, from: eye, to: point) : (point - eye).length
            let part = inside * fog.minimum.w
            optical += part
            coloured += fog.colour.xyz * part
        }
        guard optical > 0 else { return .zero }
        let slice = FroxelGrid.slice(ofDepth: depth, near: uniforms.origin.w, far: uniforms.forward.w)
        let reached = gathered * min(slice, 1)
        let colour = (reached.xyz + coloured / optical * colourWeight) / (reached.w + colourWeight)
        return SIMD4(colour, FogVolumeMaths.opacity(of: optical))
    }
}
