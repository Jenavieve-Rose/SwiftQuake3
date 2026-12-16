// SPDX-License-Identifier: GPL-2.0-or-later
//
// Material.metal
//
// Draws one stage of a material, as id's back end drew one pass (`R_DrawElements` after `GL_State`,
// `tr_shade.c`). The stage's colours and texture coordinates are already worked out for each vertex; this pass
// samples the stage's texture, multiplies by the colour, combines a second texture when two stages became one,
// and drops fragments the stage's alpha test fails. Blending is the pipeline's; depth is the depth-stencil state's.

#include <metal_stdlib>
#include "ShaderTypes.h"
using namespace metal;

/// The stage's alpha test: 0 for none, 1 for `GT0`, 2 for `LT128`, 3 for `GE128` (`GLS_ATEST_*`, `tr_local.h`).
constant uint materialAlphaTest [[function_constant(0)]];

/// How the second texture goes with the first: 0 for no second texture, 1 for `GL_MODULATE`, 2 for `GL_ADD`.
constant uint materialMultitexture [[function_constant(1)]];

/// A stage's vertex as the rasterizer interpolates it.
struct MaterialFragmentIn {
    /// The position in clip space.
    float4 position [[position]];

    /// The first texture's coordinates.
    float2 texture0;

    /// The second texture's coordinates.
    float2 texture1;

    /// The colour and alpha.
    float4 colour;
};

/// A stage's vertex as the vertex stage writes it: what the rasterizer interpolates, matched to
/// `MaterialFragmentIn` by name, and the distance from a portal view's plane.
struct MaterialVertexOut {
    /// The position in clip space.
    float4 position [[position]];

    /// The first texture's coordinates.
    float2 texture0;

    /// The second texture's coordinates.
    float2 texture1;

    /// The colour and alpha.
    float4 colour;

    /// How far the vertex is in front of a portal view's plane; the rasterizer cuts where it is negative
    /// (`GL_CLIP_PLANE0`, `RB_BeginDrawingView`).
    float clipDistance [[clip_distance]] [1];
};

/// Vertex stage of a material stage: places a vertex and passes on its coordinates and colour.
///
/// - vertexID: The vertex's index in `vertices`, from the draw's index buffer.
/// - vertices: The stage's vertices, at buffer index 0 of the argument table.
/// - uniforms: The draw's matrix, at buffer index 1.
/// - Returns: The vertex in clip space with its coordinates, colour and distance from a portal view's plane.
vertex MaterialVertexOut materialVertex(
    uint vertexID [[vertex_id]], const device MaterialVertex *vertices [[buffer(0)]],
    constant MaterialUniforms &uniforms [[buffer(1)]]) {
    MaterialVertex input = vertices[vertexID];
    MaterialVertexOut out;
    out.position = uniforms.clipFromWorld * input.position;
    out.clipDistance[0] = dot(uniforms.clipPlane, float4(input.position.xyz, 1));
    out.texture0 = input.texture0;
    out.texture1 = input.texture1;
    out.colour = input.colour;
    return out;
}

/// Returns coordinates in the texture's own space as coordinates in the texture it is drawn from.
///
/// - point: The coordinates.
/// - window: Where the texture lies; the identity for a texture of its own.
/// - Returns: The coordinates clamped to the window's bounds, then scaled and moved.
static float2 windowed(float2 point, constant TextureWindow &window) {
    return clamp(point, window.bounds.xy, window.bounds.zw) * window.transform.xy + window.transform.zw;
}

/// Fragment stage of a material stage: the texture times the colour, the second texture combined, alpha tested.
///
/// `GL_MODULATE` multiplies colour and alpha by the second texture's. `GL_ADD` adds the second texture's colour,
/// clamped to 1, and multiplies the alphas.
///
/// - in: The interpolated vertex.
/// - texture0: The stage's texture, at texture index 0.
/// - texture1: The second texture, at texture index 1; any texture when there is none.
/// - sampler0: The first texture's sampler, at sampler index 0.
/// - sampler1: The second texture's sampler, at sampler index 1.
/// - window0: Where the first texture lies in `texture0`, at buffer index 2.
/// - window1: Where the second texture lies in `texture1`, at buffer index 3.
/// - Returns: The colour that the pipeline blends with what is drawn.
fragment float4 materialFragment(
    MaterialFragmentIn in [[stage_in]], texture2d<float> texture0 [[texture(0)]],
    texture2d<float> texture1 [[texture(1)]], sampler sampler0 [[sampler(0)]], sampler sampler1 [[sampler(1)]],
    constant TextureWindow &window0 [[buffer(2)]], constant TextureWindow &window1 [[buffer(3)]]) {
    float4 colour = texture0.sample(sampler0, windowed(in.texture0, window0)) * in.colour;
    if (materialMultitexture == 1) {
        colour *= texture1.sample(sampler1, windowed(in.texture1, window1));
    } else if (materialMultitexture == 2) {
        float4 second = texture1.sample(sampler1, windowed(in.texture1, window1));
        colour = float4(min(colour.rgb + second.rgb, 1.0), colour.a * second.a);
    }
    // GL_State (tr_backend.c): glAlphaFunc GL_GREATER 0, GL_LESS 0.5 and GL_GEQUAL 0.5.
    if ((materialAlphaTest == 1 && colour.a <= 0.0) || (materialAlphaTest == 2 && colour.a >= 0.5)
        || (materialAlphaTest == 3 && colour.a < 0.5)) {
        discard_fragment();
    }
    return colour;
}
