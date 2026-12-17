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
#include "MaterialShading.h"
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

/// Fragment stage of a material stage: the texture times the colour, the second texture combined, alpha tested
/// (`shadedColour`, MaterialShading.h).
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
    return shadedColour(
        in.colour, in.texture0, in.texture1, texture0, texture1, sampler0, sampler1, window0, window1,
        materialMultitexture, materialAlphaTest);
}
