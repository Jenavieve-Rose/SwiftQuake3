// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import simd

/// How the froxel volume reads volumetric fog's shadow maps, the Swift reference of `sunShadow` and `lightShadow`
/// in `Shaders/FogVolume.metal` (doc D-21).
///
/// Each test reads one texel, the one the point falls in, with no filtering: the grid's jitter and the frames
/// blended together soften the edges. A point outside the sun's maps is lit. A light's maps are compared as
/// distances along the face's axis, since their perspective depth packs the far half tightly.
///
/// ```swift
/// let lookup = FroxelShadowLookup(
///     sun: { FroxelShadows.sun($0, uniforms: uniforms, worldSize: 2048, movingSize: 1024,
///                              world: worldDepth, moving: movingDepth) },
///     light: { FroxelShadows.light($0, at: $1, uniforms: uniforms, views: views, size: 512, depth: lightDepth) })
/// ```
public enum FroxelShadows {
    /// Returns 1 if one of the sun's maps sees a point, or the point is outside it; otherwise, 0.
    ///
    /// - Parameters:
    ///   - point: The point, in world units.
    ///   - matrix: The map's matrix from world space to its clip space, a parallel projection.
    ///   - bias: How far past the map's depth the point may lie, in depth units.
    ///   - size: The map's texels a side.
    ///   - depth: Returns the map's depth at a texel, x and y from the top-left.
    /// - Returns: 0 or 1.
    public static func sunMap(
        _ point: Vector3, matrix: simd_float4x4, bias: Float, size: Int, depth: (SIMD2<Int>) -> Float
    ) -> Float {
        let clip = matrix * SIMD4(point, 1)
        let place = SIMD2(clip.x * 0.5 + 0.5, 0.5 - clip.y * 0.5)
        guard place.x >= 0, place.y >= 0, place.x < 1, place.y < 1 else { return 1 }
        let last = Float(size - 1)
        let texel = SIMD2(Int(min(place.x * Float(size), last)), Int(min(place.y * Float(size), last)))
        return clip.z <= depth(texel) + bias ? 1 : 0
    }

    /// Returns 1 if the sun reaches a point through both its maps; otherwise, 0.
    ///
    /// - Parameters:
    ///   - point: The point, in world units.
    ///   - uniforms: The frame's uniforms, with the maps' matrices and biases.
    ///   - worldSize: The static map's texels a side.
    ///   - movingSize: The moving map's texels a side.
    ///   - world: Returns the static map's depth at a texel.
    ///   - moving: Returns the moving map's depth at a texel; read only when the map was drawn this frame.
    /// - Returns: 0 or 1.
    public static func sun(
        _ point: Vector3, uniforms: FroxelUniforms, worldSize: Int, movingSize: Int, world: (SIMD2<Int>) -> Float,
        moving: (SIMD2<Int>) -> Float
    ) -> Float {
        let seen = sunMap(point, matrix: uniforms.sunWorld, bias: uniforms.shadowBias.x, size: worldSize, depth: world)
        guard seen != 0, uniforms.sunLight.w != 0 else { return seen }
        return sunMap(point, matrix: uniforms.sunMoving, bias: uniforms.shadowBias.y, size: movingSize, depth: moving)
    }

    /// Returns 1 if a light reaches a point through its six-sided map, or it has none; otherwise, 0.
    ///
    /// - Parameters:
    ///   - light: The light; its colour's w is its slot, -1 without a map.
    ///   - point: The point, in world units.
    ///   - uniforms: The frame's uniforms: the bias in ``FroxelUniforms/shadowBias`` z, the maps' near distance in w.
    ///   - views: The frame's shadow views (``FramePlan/shadowViews``): the sun's first, then six for each slot.
    ///   - size: The maps' texels a side.
    ///   - depth: Returns a map's depth at a texel and layer, six layers a slot.
    /// - Returns: 0 or 1.
    public static func light(
        _ light: FroxelLight, at point: Vector3, uniforms: FroxelUniforms, views: [simd_float4x4], size: Int,
        depth: (SIMD2<Int>, Int) -> Float
    ) -> Float {
        let slot = Int(light.colour.w)
        let offset = point - light.origin.xyz
        guard slot >= 0, offset != .zero else { return 1 }
        let face = LightProjection.face(of: offset)
        let layer = 6 * slot + face
        let clip = views[1 + layer] * SIMD4(point, 1)
        let x = clip.x / clip.w * 0.5 + 0.5
        let y = 0.5 - clip.y / clip.w * 0.5
        let mapped = clip.z / clip.w
        let last = Float(size - 1)
        let texel = SIMD2(Int(min(max(x * Float(size), 0), last)), Int(min(max(y * Float(size), 0), last)))
        let near = uniforms.shadowBias.w
        let radius = max(light.origin.w, near * 2)
        let scale = radius / (radius - near)
        let mapDistance = scale * near / max(scale - depth(texel, layer), 1e-6)
        let ownDistance = scale * near / max(scale - mapped, 1e-6)
        return ownDistance <= mapDistance + uniforms.shadowBias.z ? 1 : 0
    }
}
