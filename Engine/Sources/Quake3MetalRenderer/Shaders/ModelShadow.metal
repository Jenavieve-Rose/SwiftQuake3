// SPDX-License-Identifier: GPL-2.0-or-later
//
// ModelShadow.metal
//
// Shadow-mapped model shadows under `cg_shadows 4` (doc D-22), in place of id's stencil shadows (`tr_shadows.c`).
//
// - The maps: one depth array, two layers for each of the frame's shadows, drawn each frame in one pass along each
//   shadow's light. Layer 2 × slot holds the shadow's models, 2 × slot + 1 the world's casters inside its box. A
//   draw's base instance picks the layer; the shadow's projection is `shadows[layer / 2]`. Depth only: the
//   pipelines have no fragment stage.
// - The receiving pass: drawn over the world's own surfaces where their depth is, multiplying the frame by the
//   shadows' darkness. A point is darkened where a model is nearer the light than it and no world surface is, so only
//   the first surface under a model darkens, softened by comparing four places and fading with distance from it.

#include <metal_stdlib>
#include "ShaderTypes.h"
using namespace metal;

/// How much of the frame a full shadow takes away: id's shadows multiplied it by 0.6 (`RB_ShadowFinish`).
constant float modelShadowDarkness = 0.4f;

/// How far, in world units, a point may be behind the nearest world surface and still count as that surface.
constant float modelShadowWorldBias = 2.0f;

/// How far, in world units, a point must be behind a model to be in its shadow.
constant float modelShadowCasterBias = 1.0f;

/// What a map's vertex stages give the rasteriser: a position in the shadow's map and the layer to draw in.
struct ModelShadowMapOut {
    /// The position in the map's clip space.
    float4 position [[position]];

    /// The layer of the maps: 2 × slot for the models, 2 × slot + 1 for the world.
    uint layer [[render_target_array_index]];
};

/// Vertex stage of a shadow's world layer: one corner of the world's casters near the shadow.
///
/// - instanceID: The layer, 2 × slot + 1, from the draw's base instance.
/// - points: The casters' corners in world units, w 1 (buffer 0).
/// - shadows: The frame's shadows (buffer 2).
/// Returns the corner in the map's clip space, and the layer.
vertex ModelShadowMapOut modelShadowWorldVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                                const device float4 *points [[buffer(0)]],
                                                const device ModelShadowData *shadows [[buffer(2)]]) {
    return { shadows[instanceID / 2].mapFromWorld * points[vertexID], instanceID };
}

/// Vertex stage of a shadow's model layer: one vertex of a model's batch.
///
/// - instanceID: The layer, 2 × slot, from the draw's base instance.
/// - vertices: The batch's vertices in the frame, in the entity's space, after any deform (buffer 0).
/// - model: The matrix from the entity's space to world space in `clipFromWorld` (buffer 1).
/// - shadows: The frame's shadows (buffer 2).
/// Returns the vertex in the map's clip space, and the layer.
vertex ModelShadowMapOut modelShadowCasterVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                                 const device SurfaceVertex *vertices [[buffer(0)]],
                                                 constant MaterialUniforms &model [[buffer(1)]],
                                                 const device ModelShadowData *shadows [[buffer(2)]]) {
    float4 world = model.clipFromWorld * vertices[vertexID].position;
    return { shadows[instanceID / 2].mapFromWorld * world, instanceID };
}

/// A world surface's vertex in the receiving pass as the vertex stage writes it.
struct ModelShadowVertexOut {
    /// The position in clip space.
    float4 position [[position]];

    /// The position in world units.
    float3 world;

    /// How far the vertex is in front of a portal view's plane; the rasterizer cuts where it is negative.
    float clipDistance [[clip_distance]] [1];
};

/// A world surface's point in the receiving pass as the rasterizer interpolates it, matched to
/// `ModelShadowVertexOut` by name.
struct ModelShadowFragmentIn {
    /// The position in clip space.
    float4 position [[position]];

    /// The position in world units.
    float3 world;
};

/// Vertex stage of the receiving pass: one of a world batch's vertices, as the stage kernel wrote it.
///
/// - vertexID: The vertex's index in `vertices`, from the draw's index buffer.
/// - vertices: The pass's vertices, in world units, at buffer index 0.
/// - uniforms: The view's matrix, at buffer index 1.
/// Returns the vertex in clip space, its place in the world and its distance from a portal view's plane.
vertex ModelShadowVertexOut modelShadowVertex(uint vertexID [[vertex_id]],
                                              const device MaterialVertex *vertices [[buffer(0)]],
                                              constant MaterialUniforms &uniforms [[buffer(1)]]) {
    float4 position = vertices[vertexID].position;
    ModelShadowVertexOut out;
    out.position = uniforms.clipFromWorld * position;
    out.world = position.xyz;
    out.clipDistance[0] = dot(uniforms.clipPlane, float4(position.xyz, 1));
    return out;
}

/// Returns how much a shadow covers a world point, 0 to 1.
///
/// - point: The point, in world units.
/// - shadow: The shadow.
/// - slot: The shadow's place in the frame, whose layers are 2 × slot and 2 × slot + 1.
/// - maps: The maps.
/// - compare: A linear sampler comparing with `lessEqual`, clamped to the edges.
static float shadowCover(float3 point, ModelShadowData shadow, uint slot, depth2d_array<float> maps,
                         sampler compare) {
    float4 place = shadow.mapFromWorld * float4(point, 1);
    float extent = max(abs(place.x), abs(place.y));
    if (extent >= 1 || place.z < 0 || place.z > 1) {
        return 0;
    }
    float depthLength = shadow.parameters.x;
    float size = float(maps.get_width());
    float2 coordinates = float2(place.x * 0.5f + 0.5f, 0.5f - place.y * 0.5f);
    uint2 texel = min(uint2(coordinates * size), uint2(size - 1));
    // A world surface nearer the light than the point is what the shadow falls on instead.
    float world = maps.read(texel, 2 * slot + 1);
    if (place.z > world + modelShadowWorldBias / depthLength) {
        return 0;
    }
    float reference = place.z - modelShadowCasterBias / depthLength;
    float step = 0.75f / size;
    float lit = maps.sample_compare(compare, coordinates + float2(-step, -step), 2 * slot, reference)
        + maps.sample_compare(compare, coordinates + float2(step, -step), 2 * slot, reference)
        + maps.sample_compare(compare, coordinates + float2(-step, step), 2 * slot, reference)
        + maps.sample_compare(compare, coordinates + float2(step, step), 2 * slot, reference);
    float cover = 1 - lit * 0.25f;
    if (cover <= 0) {
        return 0;
    }
    // Fades with the distance from the model along the light, and towards the map's edges.
    float caster = maps.read(texel, 2 * slot);
    float distance = max((place.z - caster) * depthLength, 0.0f);
    float fade = 1 - smoothstep(shadow.parameters.z, shadow.parameters.y, distance);
    float edge = saturate((1 - extent) * 8);
    return cover * fade * edge;
}

/// Fragment stage of the receiving pass: the darkness of the strongest shadow on the point, as a colour the
/// pipeline multiplies the frame by.
///
/// Overlapping shadows don't darken twice, as id's single darkening pass didn't.
///
/// - in: The interpolated point.
/// - maps: The model shadows' maps, at texture index 2.
/// - compare: Their comparing sampler, at sampler index 2.
/// - shadows: The frame's shadows, at buffer index 4; each's `parameters.w` is their number.
/// Returns 1 where nothing is shadowed, down to 0.6 under a full shadow.
fragment float4 modelShadowFragment(ModelShadowFragmentIn in [[stage_in]],
                                    depth2d_array<float> maps [[texture(2)]], sampler compare [[sampler(2)]],
                                    const device ModelShadowData *shadows [[buffer(4)]]) {
    uint count = uint(shadows[0].parameters.w);
    float cover = 0;
    for (uint slot = 0; slot < count; slot++) {
        cover = max(cover, shadowCover(in.world, shadows[slot], slot, maps, compare));
    }
    return float4(float3(1 - modelShadowDarkness * cover), 1);
}
