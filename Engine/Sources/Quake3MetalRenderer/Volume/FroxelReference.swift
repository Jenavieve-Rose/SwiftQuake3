// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
import simd

/// The froxel volume's two kernels in Swift, the reference they are tested against (T14F.2, doc D-21).
///
/// `froxelInject` fills each froxel with the fog along its stretch of its column's ray: the optical depth, exact
/// through each fog box (``FogVolumeMaths/lengthInside(_:from:to:)``), and the colour the fog shows there, which
/// is the fogs' glow and colour weighted by their share of the depth, lit by the light at one point of the stretch
/// (``FroxelLighting``). It writes the colour times the depth, and the depth, so that filtering the last frame's
/// grid weights colours by their fog. `froxelIntegrate` then walks each column from the viewer, as
/// ``FogVolumeMaths/integrate(_:)`` does, and writes after each slice the light gathered so far and the opacity,
/// id's curve of the optical depth. The GPU keeps both grids in half precision, which ``halfPrecision(_:)``
/// copies.
///
/// ```swift
/// let inputs = FroxelReference.Inputs(uniforms: uniforms, fogs: fogs, lights: [], grid: [], shadows: lookup)
/// let injected = (0..<FroxelGrid.depth).map {
///     FroxelReference.halfPrecision(FroxelReference.inject(column: 80, row: 45, slice: $0, inputs: inputs))
/// }
/// let integrated = FroxelReference.integrate(injected)
/// ```
public enum FroxelReference {
    /// What the kernels read: the frame's uniforms, the world's fogs and light grid, the frame's lights, and how
    /// the shadow maps see each point.
    public struct Inputs {
        /// The frame's uniforms.
        public var uniforms: FroxelUniforms

        /// The fogs, ``FroxelUniforms/counts`` x of them.
        public var fogs: [FroxelFog]

        /// The frame's lights, ``FroxelUniforms/counts`` y of them.
        public var lights: [FroxelLight]

        /// The light grid's points (``FroxelVolume/gridPoints(of:)``).
        public var grid: [SIMD4<Float>]

        /// How much of each light reaches a point.
        public var shadows: FroxelShadowLookup

        /// Creates the inputs.
        ///
        /// - Parameters:
        ///   - uniforms: The frame's uniforms.
        ///   - fogs: The fogs.
        ///   - lights: The lights.
        ///   - grid: The light grid's points.
        ///   - shadows: The shadow lookup.
        public init(
            uniforms: FroxelUniforms, fogs: [FroxelFog], lights: [FroxelLight], grid: [SIMD4<Float>],
            shadows: FroxelShadowLookup
        ) {
            self.uniforms = uniforms
            self.fogs = fogs
            self.lights = lights
            self.grid = grid
            self.shadows = shadows
        }
    }

    /// Returns the ray through a column of the grid, scaled so that its forward part is 1.
    ///
    /// - Parameters:
    ///   - column: The column, 0 to ``FroxelGrid/width`` - 1.
    ///   - row: The row, 0 to ``FroxelGrid/height`` - 1.
    ///   - uniforms: The uniforms with the view.
    /// - Returns: The ray through the column's centre.
    public static func ray(column: Int, row: Int, uniforms: FroxelUniforms) -> Vector3 {
        let place =
            (SIMD2<Float>(Float(column), Float(row)) + 0.5) / SIMD2(Float(FroxelGrid.width), Float(FroxelGrid.height))
        let x = place.x * 2 - 1
        let y = 1 - place.y * 2
        return uniforms.forward.xyz - uniforms.left.xyz * (x * uniforms.left.w) + uniforms.up.xyz * (y * uniforms.up.w)
    }

    /// Returns a froxel's value as `froxelInject` works it out on the first frame, with no light kept from before:
    /// the colour times the optical depth in rgb, and the optical depth in w.
    ///
    /// - Parameters:
    ///   - column: The froxel's column.
    ///   - row: Its row.
    ///   - slice: Its slice, 0 to ``FroxelGrid/depth`` - 1.
    ///   - inputs: What the kernel reads.
    /// - Returns: The value in single precision; zero where the stretch crosses no fog.
    public static func inject(column: Int, row: Int, slice: Int, inputs: Inputs) -> SIMD4<Float> {
        let uniforms = inputs.uniforms
        let origin = uniforms.origin.xyz
        let ray = ray(column: column, row: row, uniforms: uniforms)
        let (near, far) = (uniforms.origin.w, uniforms.forward.w)
        let start = origin + ray * FroxelGrid.depth(ofSlice: Float(slice), near: near, far: far)
        let end = origin + ray * FroxelGrid.depth(ofSlice: Float(slice + 1), near: near, far: far)
        var depth: Float = 0
        var glow = SIMD3<Float>.zero
        var albedo = SIMD3<Float>.zero
        for fog in inputs.fogs.prefix(Int(uniforms.counts.x)) {
            let box = Bounds(minimum: fog.minimum.xyz, maximum: fog.maximum.xyz)
            let length =
                fog.colour.w != 0 ? FogVolumeMaths.lengthInside(box, from: start, to: end) : (end - start).length
            let optical = length * fog.minimum.w
            depth += optical
            glow += fog.colour.xyz * (optical * fog.maximum.w)
            albedo += fog.colour.xyz * optical
        }
        guard depth > 0 else { return .zero }
        let point = origin + ray * FroxelGrid.depth(ofSlice: Float(slice) + uniforms.jitter.x, near: near, far: far)
        let light = FroxelLighting.light(
            at: point, view: simd_normalize(ray), uniforms: uniforms, lights: inputs.lights, grid: inputs.grid,
            shadows: inputs.shadows)
        let colour = (glow + albedo * light) / depth
        return SIMD4(colour * depth, depth)
    }

    /// Returns a column's light and opacity after each slice, as `froxelIntegrate` works them out.
    ///
    /// - Parameter injected: The column's injected values, nearest first, as the grid holds them.
    /// - Returns: After each slice: the light gathered in rgb, the opacity in w.
    public static func integrate(_ injected: [SIMD4<Float>]) -> [SIMD4<Float>] {
        var depth: Float = 0
        var opacity: Float = 0
        var scattered = SIMD3<Float>.zero
        return injected.map { value in
            if value.w > 0 {
                let next = FogVolumeMaths.opacity(of: depth + value.w)
                scattered += value.xyz / value.w * (next - opacity)
                depth += value.w
                opacity = next
            }
            return SIMD4(scattered, opacity)
        }
    }

    /// Returns a value rounded to half precision, as the grid's textures keep it.
    ///
    /// - Parameter value: The value.
    /// - Returns: Each component rounded to the nearest `Float16`.
    public static func halfPrecision(_ value: SIMD4<Float>) -> SIMD4<Float> {
        SIMD4<Float>(SIMD4<Float16>(value))
    }
}
