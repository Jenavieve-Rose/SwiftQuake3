// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A fog that the volumetric fog (`r_fog 2`, doc D-21) fills its grid from: a map's fog volume, or the haze.
///
/// A map's fog brush is a box: id's `R_LoadFogs` keeps the bounds of its first six sides, which are the axial
/// ones. Its density is set by the material's `fogparms` depth: a ray that travels ``distanceToOpaque`` through
/// it is fully fogged, as in id's fog. The haze (`r_fogHaze`) has no box and fills everything.
///
/// ```swift
/// let volume = FogVolume(fog: world.fogs[number], glows: true)
/// let depth = FogVolumeMaths.opticalDepth(from: eye, to: point, through: [volume])
/// ```
public struct FogVolume: Equatable, Sendable {
    /// The box the fog fills, or `nil` for the haze, which fills everything.
    public var bounds: Bounds?

    /// The fog's colour, red, green and blue, 0 to 1.
    public var colour: SIMD3<Float>

    /// The distance a ray travels through the fog before it is fully fogged, in world units; at least 1.
    public var distanceToOpaque: Float

    /// A Boolean value that indicates whether the fog shows its own colour without any light, as id's fog does;
    /// the haze shows only the light it scatters.
    public var glows: Bool

    /// Creates a fog from its box, colour and depth.
    ///
    /// - Parameters:
    ///   - bounds: The box, or `nil` for the haze.
    ///   - colour: The colour, each channel 0 to 1.
    ///   - distanceToOpaque: The distance to opaque, in world units; values under 1 count as 1, as id's
    ///     `R_LoadFogs` counts them.
    ///   - glows: `true` for a map's fog, `false` for the haze.
    public init(bounds: Bounds?, colour: SIMD3<Float>, distanceToOpaque: Float, glows: Bool) {
        self.bounds = bounds
        self.colour = colour
        self.distanceToOpaque = max(distanceToOpaque, 1)
        self.glows = glows
    }

    /// Creates the volume of a map's fog.
    ///
    /// The colour is the bytes id draws (`colorInt`), and the distance comes from the fog's texture-coordinate
    /// scale, `1 / (8 · depthForOpaque)`.
    ///
    /// - Parameters:
    ///   - fog: The map's fog.
    ///   - glows: Whether the fog shows its own colour without light; map fogs do (owner's call, D-21).
    public init(fog: WorldFog, glows: Bool = true) {
        let colour = SIMD3<Float>(Float(fog.colour.x), Float(fog.colour.y), Float(fog.colour.z)) / 255
        self.init(
            bounds: fog.bounds, colour: colour,
            distanceToOpaque: fog.distanceScale > 0 ? 1 / (8 * fog.distanceScale) : 1, glows: glows)
    }
}

/// The volumetric fog's maths, the Swift reference of the grid's compute passes (`Shaders/FogVolume.metal`).
///
/// A ray's *optical depth* is the sum, over the fogs it crosses, of the distance it travels in each divided by
/// that fog's ``FogVolume/distanceToOpaque``. Its opacity is id's density curve of that depth,
/// `sqrt(min(depth, 1))` (`R_FogFactor` and `tr.fogTable`, `tr_image.c`), so a plain fog volume fogs exactly as
/// id's does at every distance, not only at the distance to opaque (T14F.2). Light is gathered front to back:
/// each stretch of the ray adds its own colour, weighted by how much the opacity rises across it.
///
/// ```swift
/// let slices = [FogVolumeMaths.Slice(opticalDepth: 0.2, colour: [0.5, 0.5, 0.6])]
/// let (scattered, transmittance) = FogVolumeMaths.integrate(slices)
/// let shown = surface * transmittance + scattered
/// ```
public enum FogVolumeMaths {
    /// One stretch of a ray, as a slice of the grid holds it.
    public struct Slice: Equatable, Sendable {
        /// The stretch's optical depth: the distance through each fog over that fog's distance to opaque, summed.
        public var opticalDepth: Float

        /// The colour the stretch's fog shows: its own glow and the light it scatters toward the viewer.
        public var colour: SIMD3<Float>

        /// Creates a slice.
        ///
        /// - Parameters:
        ///   - opticalDepth: The stretch's optical depth, 0 or more.
        ///   - colour: The colour its fog shows.
        public init(opticalDepth: Float, colour: SIMD3<Float>) {
            self.opticalDepth = opticalDepth
            self.colour = colour
        }
    }

    /// Returns the opacity of an optical depth: id's fog curve, without its table's 256 steps.
    ///
    /// ```swift
    /// FogVolumeMaths.opacity(of: 0.25)  // 0.5
    /// FogVolumeMaths.opacity(of: 3)     // 1
    /// ```
    ///
    /// - Parameter opticalDepth: The optical depth; values under 0 count as 0.
    /// - Returns: The opacity, 0 to 1.
    public static func opacity(of opticalDepth: Float) -> Float {
        min(max(opticalDepth, 0), 1).squareRoot()
    }

    /// Returns the length of the part of a segment inside a box (the slab test).
    ///
    /// - Parameters:
    ///   - bounds: The box.
    ///   - start: The segment's start.
    ///   - end: The segment's end.
    /// - Returns: The length inside, in world units; 0 when the segment misses the box.
    public static func lengthInside(_ bounds: Bounds, from start: Vector3, to end: Vector3) -> Float {
        let direction = end - start
        var near: Float = 0
        var far: Float = 1
        for axis in 0..<3 {
            if direction[axis] == 0 {
                if start[axis] < bounds.minimum[axis] || start[axis] > bounds.maximum[axis] { return 0 }
                continue
            }
            let first = (bounds.minimum[axis] - start[axis]) / direction[axis]
            let second = (bounds.maximum[axis] - start[axis]) / direction[axis]
            near = max(near, min(first, second))
            far = min(far, max(first, second))
        }
        return far > near ? (far - near) * direction.length : 0
    }

    /// Returns the optical depth of the segment from `start` to `end` through `fogs`.
    ///
    /// - Parameters:
    ///   - start: The segment's start, usually the viewer.
    ///   - end: The segment's end.
    ///   - fogs: The fogs; one without a box counts along the whole segment.
    /// - Returns: The optical depth.
    public static func opticalDepth(from start: Vector3, to end: Vector3, through fogs: [FogVolume]) -> Float {
        fogs.reduce(0) { sum, fog in
            let length = fog.bounds.map { lengthInside($0, from: start, to: end) } ?? (end - start).length
            return sum + length / fog.distanceToOpaque
        }
    }

    /// Returns the light a ray gathers through a run of slices, front to back, and how much of what lies behind
    /// them still shows.
    ///
    /// Each slice adds its colour times the rise in opacity across it; the transmittance is one minus the opacity
    /// of the whole depth. A single slice of one colour therefore gives id's blend, `surface · (1 − a) + colour · a`.
    ///
    /// - Parameter slices: The slices, nearest first.
    /// - Returns: The light gathered, and the transmittance, 0 to 1.
    public static func integrate(_ slices: [Slice]) -> (scattered: SIMD3<Float>, transmittance: Float) {
        var depth: Float = 0
        var opacity: Float = 0
        var scattered = SIMD3<Float>.zero
        for slice in slices {
            depth += max(slice.opticalDepth, 0)
            let next = self.opacity(of: depth)
            scattered += slice.colour * (next - opacity)
            opacity = next
        }
        return (scattered, 1 - opacity)
    }
}
