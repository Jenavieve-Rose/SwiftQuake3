// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// What fog does to one batch: the vectors that turn a point into fog texture coordinates, and the fog's colour
/// (`RB_CalcFogTexCoords`, `tr_shade_calc.c`).
///
/// A point's *s* coordinate grows with its distance from the viewer along the view's forward axis, scaled so that
/// the fog is opaque at the material's `depthForOpaque`; its *t* coordinate says how far it is under the fog's
/// visible surface, cut where a viewer outside the fog sees the surface. The fog image, or ``FogTable`` for
/// colours, turns the pair into a density. The planner makes one for each batch in a fog volume, from the
/// batch's space and the view; the stage maths and the stage kernel read it.
///
/// ```swift
/// let fog = FogVectors(
///     colour: world.fogs[number].colour, distanceScale: world.fogs[number].distanceScale,
///     surface: world.fogs[number].surface, orientation: orientation, viewOrigin: eye, viewAxis: axis)
/// let coordinates = fog.coordinates(of: point)
/// ```
public struct FogVectors: Equatable, Sendable {
    /// The fog's colour, as bytes (`colorInt`).
    public var colour: SIMD4<UInt8>

    /// The vector whose dot product with a point, plus *w*, is the point's *s* (`fogDistanceVector`), already
    /// moved by 1/512.
    public var distance: SIMD4<Float>

    /// The vector whose dot product with a point, plus *w*, is the point's depth under the fog's surface
    /// (`fogDepthVector`); zero for a fog without a surface.
    public var depth: SIMD4<Float>

    /// The viewer's depth under the fog's surface; 1 for a fog without one (`eyeT`).
    public var eyeDepth: Float

    /// A Boolean value that indicates whether the viewer is outside the fog, above its surface.
    public var isEyeOutside: Bool { eyeDepth < 0 }

    /// Works out a batch's fog vectors as id did, from its space and the view.
    ///
    /// The forward row of the batch's model-view matrix is formed as id's `myGLMultMatrix` formed it from the
    /// entity's axes and the view's matrix, so the vectors round as id's did.
    ///
    /// - Parameters:
    ///   - colour: The fog's colour.
    ///   - distanceScale: The fog's `tcScale`, `1 / (8 · depthForOpaque)`.
    ///   - surface: The fog's visible surface, facing into the fog, or `nil` for none.
    ///   - orientation: The batch's space, the world's or an entity's.
    ///   - viewOrigin: The viewer's origin in the world.
    ///   - viewAxis: The viewer's axes.
    public init(
        colour: SIMD4<UInt8>, distanceScale: Float, surface: SIMD4<Float>?, orientation: Orientation,
        viewOrigin: Vector3, viewAxis: Axis
    ) {
        self.colour = colour
        let local = orientation.origin - viewOrigin
        // The view matrix's third column is the forward axis negated (R_RotateForViewer and s_flipMatrix).
        let column = Vector3.zero - viewAxis.forward
        let axes = [orientation.axis.forward, orientation.axis.left, orientation.axis.up]
        var distance = SIMD4<Float>(.zero, local.dot(viewAxis.forward))
        for row in 0..<3 {
            let element = axes[row].x * column.x + axes[row].y * column.y + axes[row].z * column.z
            distance[row] = -element
        }
        distance *= distanceScale
        if let surface {
            let plane = Vector3(surface.x, surface.y, surface.z)
            depth = SIMD4(
                plane.x * axes[0].x + plane.y * axes[0].y + plane.z * axes[0].z,
                plane.x * axes[1].x + plane.y * axes[1].y + plane.z * axes[1].z,
                plane.x * axes[2].x + plane.y * axes[2].y + plane.z * axes[2].z,
                -surface.w + orientation.origin.dot(plane))
            eyeDepth = orientation.viewOrigin.dot(Vector3(depth.x, depth.y, depth.z)) + depth.w
        } else {
            depth = .zero
            eyeDepth = 1
        }
        distance.w = Float(Double(distance.w) + 1.0 / 512)
        self.distance = distance
    }

    /// Returns a point's fog texture coordinates (the loop of `RB_CalcFogTexCoords`).
    ///
    /// - Parameter point: The point, in the batch's space.
    /// - Returns: *s*, the scaled distance, and *t*, 1/32 where the point is out of the fog, 31/32 deep in it.
    public func coordinates(of point: Vector3) -> SIMD2<Float> {
        let s = point.dot(Vector3(distance.x, distance.y, distance.z)) + distance.w
        var t = point.dot(Vector3(depth.x, depth.y, depth.z)) + depth.w
        if isEyeOutside {
            if t < 1 {
                t = Float(1.0 / 32)
            } else {
                // 1.0/32 + 30.0/32 * t / (t - eyeT), in double.
                t = Float(1.0 / 32 + 30.0 / 32 * Double(t) / Double(t - eyeDepth))
            }
        } else {
            t = t < 0 ? Float(1.0 / 32) : Float(31.0 / 32)
        }
        return SIMD2(s, t)
    }
}

extension FogVectors {
    /// Returns the parts of a point's fog coordinates that are linear in the point, which a rasterizer can
    /// interpolate exactly between vertices: *s*, and the point's depth under the fog's surface.
    ///
    /// Per-pixel fog (`r_fog 1`, doc D-21) has the stage kernel write these for each vertex and the fragment stage
    /// finish them with ``pixelCoordinates(fromLinear:)``. id finished them at each vertex instead, so its *t*, which
    /// is not linear in the point, was interpolated across a polygon; that smears the fog where a polygon crosses
    /// the fog's surface.
    ///
    /// ```swift
    /// let linear = fog.linearCoordinates(of: point)
    /// let coordinates = fog.pixelCoordinates(fromLinear: linear)  // within 10^-4 of fog.coordinates(of: point)
    /// ```
    ///
    /// - Parameter point: The point, in the batch's space.
    /// - Returns: *s*, and the depth under the fog's surface in world units (negative above it).
    public func linearCoordinates(of point: Vector3) -> SIMD2<Float> {
        SIMD2(
            point.dot(Vector3(distance.x, distance.y, distance.z)) + distance.w,
            point.dot(Vector3(depth.x, depth.y, depth.z)) + depth.w)
    }

    /// Returns a pixel's fog coordinates from its interpolated linear parts, in single precision as the fragment
    /// stage works them out (`Shaders/Fog.metal`).
    ///
    /// It is id's `RB_CalcFogTexCoords` after the dot products, with id's double step done in float; at a vertex
    /// it is within 10^-4 of ``coordinates(of:)`` (T14F.1).
    ///
    /// - Parameter linear: The pixel's *s* and depth under the fog's surface (``linearCoordinates(of:)``).
    /// - Returns: *s*, and *t*: 1/32 out of the fog, up to 31/32 deep in it.
    public func pixelCoordinates(fromLinear linear: SIMD2<Float>) -> SIMD2<Float> {
        let depth = linear.y
        let t: Float
        if isEyeOutside {
            t = depth < 1 ? 1 / 32 : 1 / 32 + 30 / 32 * depth / (depth - eyeDepth)
        } else {
            t = depth < 0 ? 1 / 32 : 31 / 32
        }
        return SIMD2(linear.x, t)
    }
}

/// The fading of colours by fog (`RB_CalcModulateColorsByFog` and its kin, `tr_shade_calc.c`).
///
/// The density comes from ``FogTable``, which also makes the `*fog` image the fog pass draws.
///
/// ```swift
/// let faded = FogMaths.faded(colour, by: stage.fogAdjustment, at: fog.coordinates(of: point))
/// ```
public enum FogMaths {
    /// Returns a colour faded by the fog at a point (the `adjustColorsForFog` switch of `ComputeColors`).
    ///
    /// - Parameters:
    ///   - colour: The colour.
    ///   - adjustment: Which of its channels fade.
    ///   - coordinates: The point's fog coordinates.
    /// - Returns: The faded colour; each channel is multiplied by one minus the density and cut to a byte.
    public static func faded(
        _ colour: SIMD4<UInt8>, by adjustment: FogAdjustment, at coordinates: SIMD2<Float>
    ) -> SIMD4<UInt8> {
        guard adjustment != .none else { return colour }
        let fade = Float(1.0 - Double(FogTable.factor(s: coordinates.x, t: coordinates.y)))
        func scaled(_ channel: UInt8) -> UInt8 {
            UInt8(truncatingIfNeeded: CConversion.truncated(Float(channel) * fade))
        }
        var result = colour
        if adjustment != .modulateAlpha {
            result.x = scaled(colour.x)
            result.y = scaled(colour.y)
            result.z = scaled(colour.z)
        }
        if adjustment != .modulateRGB { result.w = scaled(colour.w) }
        return result
    }
}
