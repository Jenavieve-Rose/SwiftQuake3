// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
import simd

/// How light shows in volumetric fog: the weights, the phase function and the light at a point, the Swift
/// reference of `froxelLight` in `Shaders/FogVolume.metal` (doc D-21).
///
/// A fog's colour is id's glow, which it shows without light, plus its colour times the light that reaches it
/// (owner's call, D-21). The light is the sum of three parts, each scaled by its weight:
///
/// - the world's light grid, trilinear as id samples it for models (`R_SetupEntityLighting`, `tr_light.c`):
///   ambient plus directed, both 0 to 1, corners without ambient light (inside walls) skipped;
/// - dynamic lights, falling off as id's model lighting does, `16 · radius² / distance²` over 255, with the distance
///   held at 16 or more, and faded to nothing at the light's radius; a light with a shadow map counts only where its
///   map sees the point;
/// - the sun (`q3map_sun`), its light over 255, where both its shadow maps see the point.
///
/// Dynamic lights and the sun scatter towards the viewer by the Henyey–Greenstein phase function, scaled so that
/// light scattered evenly has a phase of 1.
///
/// ```swift
/// let shadows = FroxelShadowLookup(sun: { _ in 1 }, light: { _, _ in 1 })
/// let light = FroxelLighting.light(at: point, view: direction, uniforms: uniforms, lights: [], grid: grid,
///                                  shadows: shadows)
/// ```
public enum FroxelLighting {
    /// The weight of the light grid: a quarter, since the grid's light already lights the room around the fog.
    public static let gridWeight: Float = 0.25

    /// The weight of dynamic lights: a quarter, as the grid's, since full weight made fog beside a muzzle flash
    /// or a rocket glare (owner's play test, 17 December 2026).
    public static let lightWeight: Float = 0.25

    /// The weight of the sun.
    public static let sunWeight: Float = 1

    /// The phase function's anisotropy: a little forward scattering, so shafts show most looking towards a light.
    public static let anisotropy: Float = 0.3

    /// How far a point may lie past what a light's shadow map holds and still be lit, in world units.
    public static let lightBias: Float = 4

    /// How far a point may lie past what the sun's maps hold and still be lit, in world units.
    public static let sunBias: Float = 4

    /// The most dynamic lights a frame adds to fog, as id's `MAX_DLIGHTS`.
    public static let lightCapacity = 32

    /// Returns the Henyey–Greenstein phase of light turned through an angle, scaled so that even scattering is 1.
    ///
    /// ```swift
    /// FroxelLighting.phase(1, anisotropy: 0.3)   // about 2.65: straight on
    /// FroxelLighting.phase(-1, anisotropy: 0.3)  // about 0.41: straight back
    /// ```
    ///
    /// - Parameters:
    ///   - cosine: The cosine of the angle between the light's direction of travel and the direction to the
    ///     viewer.
    ///   - anisotropy: The anisotropy, above -1 and below 1.
    /// - Returns: The phase, 1 for every angle when the anisotropy is 0.
    public static func phase(_ cosine: Float, anisotropy: Float) -> Float {
        let denominator = 1 + anisotropy * anisotropy - 2 * anisotropy * cosine
        return (1 - anisotropy * anisotropy) / (denominator * denominator.squareRoot())
    }

    /// Returns the light grid's light at a point: ambient plus directed, 0 to 1 a channel.
    ///
    /// The grid's points around the point are blended by their distances, as id blends them; the base point is held
    /// inside the grid with no fraction along an axis where it was held, corners past the grid's end and corners
    /// without ambient light are skipped, and the rest are scaled back to a whole.
    ///
    /// - Parameters:
    ///   - point: The point, in world units.
    ///   - uniforms: The uniforms, whose grid fields place the grid.
    ///   - grid: The grid's points (``FroxelVolume/gridPoints(of:)``): light in rgb, w 1 when ambient light is there.
    /// - Returns: The light, or zero without a grid.
    public static func gridLight(at point: Vector3, uniforms: FroxelUniforms, grid: [SIMD4<Float>]) -> SIMD3<Float> {
        guard uniforms.gridOrigin.w != 0 else { return .zero }
        let size = SIMD3<Int32>(truncatingIfNeeded: uniforms.gridSize.xyz)
        let scaled = (point - uniforms.gridOrigin.xyz) * uniforms.gridInverseCell.xyz
        let base = scaled.rounded(.down)
        var fraction = scaled - base
        var position = SIMD3<Int32>.zero
        for axis in 0..<3 {
            let whole = Int32(max(min(base[axis], 1e6), -1e6))
            position[axis] = min(max(whole, 0), size[axis] - 1)
            if position[axis] != whole { fraction[axis] = 0 }
        }
        var total: Float = 0
        var sum = SIMD3<Float>.zero
        for corner in 0..<8 {
            let step = SIMD3<Int32>(Int32(corner & 1), Int32(corner >> 1 & 1), Int32(corner >> 2 & 1))
            let at = position &+ step
            guard at.x < size.x, at.y < size.y, at.z < size.z else { continue }
            let sample = grid[Int((at.z * size.y + at.y) * size.x + at.x)]
            guard sample.w != 0 else { continue }
            let factors = SIMD3<Float>(
                step.x == 1 ? fraction.x : 1 - fraction.x, step.y == 1 ? fraction.y : 1 - fraction.y,
                step.z == 1 ? fraction.z : 1 - fraction.z)
            let factor = factors.x * factors.y * factors.z
            total += factor
            sum += sample.xyz * factor
        }
        return total > 0 ? sum / total : .zero
    }

    /// Returns a dynamic light's light at a point, before its shadow and weight.
    ///
    /// The strength falls off as id's light on models, `DLIGHT_AT_RADIUS` × radius² / distance² (`R_SetupEntityLighting`,
    /// `tr_light.c`), with the distance held at 16 or more, and is capped at full strength, as id clamps a lit
    /// colour at 255: without the cap, fog beside a rocket or a muzzle flash shone many times brighter than full
    /// light. A window then takes it smoothly to zero at the radius.
    ///
    /// - Parameters:
    ///   - light: The light.
    ///   - point: The point, in world units.
    ///   - view: The direction from the viewer to the point, of unit length.
    ///   - anisotropy: The phase function's anisotropy.
    /// - Returns: The light, or zero at or past the light's radius.
    public static func dynamicLight(
        _ light: FroxelLight, at point: Vector3, view: Vector3, anisotropy: Float
    ) -> SIMD3<Float> {
        let offset = point - light.origin.xyz
        let distance = offset.length
        let radius = light.origin.w
        guard distance < radius else { return .zero }
        let held = max(distance, 16)
        let strength = min(16 * radius * radius / (held * held) / 255, 1)
        let reach = distance / radius
        let edge = max(1 - reach * reach * reach * reach, 0)
        let cosine = distance > 0 ? -(offset / distance).dot(view) : 1
        return light.colour.xyz * (strength * (edge * edge) * phase(cosine, anisotropy: anisotropy))
    }

    /// Returns the light at a point in fog: the grid's, the dynamic lights' and the sun's, weighted.
    ///
    /// - Parameters:
    ///   - point: The point, in world units.
    ///   - view: The direction from the viewer to the point, of unit length.
    ///   - uniforms: The frame's uniforms.
    ///   - lights: The frame's lights, ``FroxelUniforms/counts`` y of them.
    ///   - grid: The world's light grid points.
    ///   - shadows: How much of each light reaches the point.
    /// - Returns: The light, 0 to 1 a channel for ordinary light.
    public static func light(
        at point: Vector3, view: Vector3, uniforms: FroxelUniforms, lights: [FroxelLight], grid: [SIMD4<Float>],
        shadows: FroxelShadowLookup
    ) -> SIMD3<Float> {
        let weights = uniforms.weights
        var total = gridLight(at: point, uniforms: uniforms, grid: grid) * weights.x
        for light in lights.prefix(Int(uniforms.counts.y)) {
            let strength = dynamicLight(light, at: point, view: view, anisotropy: weights.w)
            if strength == .zero { continue }
            total += strength * (weights.y * shadows.light(light, point))
        }
        if uniforms.sunDirection.w != 0 {
            let strength = phase(uniforms.sunDirection.xyz.dot(view), anisotropy: weights.w) * shadows.sun(point)
            total += uniforms.sunLight.xyz * (weights.z * strength)
        }
        return total
    }
}

/// How much of each light reaches a point in fog, for ``FroxelLighting/light(at:view:uniforms:lights:grid:shadows:)``:
/// 1 where it is lit, 0 where it is shadowed.
///
/// The GPU reads its shadow maps; a test hands the reference the same maps read back, through
/// ``FroxelShadows``.
///
/// ```swift
/// let unshadowed = FroxelShadowLookup(sun: { _ in 1 }, light: { _, _ in 1 })
/// ```
public struct FroxelShadowLookup {
    /// Returns how much of the sun reaches a point.
    public var sun: (Vector3) -> Float

    /// Returns how much of a light reaches a point.
    public var light: (FroxelLight, Vector3) -> Float

    /// Creates a lookup from its two closures.
    ///
    /// - Parameters:
    ///   - sun: Called with a point; returns 0 or 1.
    ///   - light: Called with a light and a point; returns 0 or 1.
    public init(sun: @escaping (Vector3) -> Float, light: @escaping (FroxelLight, Vector3) -> Float) {
        self.sun = sun
        self.light = light
    }
}
