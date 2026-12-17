// SPDX-License-Identifier: GPL-2.0-or-later
//
// MaterialFog.metal
//
// A material stage in a fog, with the fog worked out at each pixel (`r_fog` 1 and 2, doc D-21). id worked out a
// point's fog coordinates at each vertex (`RB_CalcFogTexCoords`, `tr_shade_calc.c`) and the rasterizer
// interpolated them, but their t is not linear in the point, so a polygon crossing the fog's surface fogged
// wrongly between its vertices. Here the vertex stage passes the point on, the rasterizer interpolates it, which
// is exact, and the fragment stage works out id's coordinates and density (`R_FogFactor`, `tr_image.c`) from it.
// A fading stage fades its colour before its textures, as id faded each vertex's colour (`ComputeColors`); the fog
// pass (`RB_FogPass`) draws the fog's colour with the density as its alpha, as id's `*fog` image held it.
//
// The fog's maths are StageFog.h's, compiled here in safe floating-point mode as in the stage kernel, so a
// pixel at a vertex gets the vertex's value (T14F.1). `FogVectors.pixelCoordinates(fromLinear:)` in Swift is
// the reference.

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "MaterialShading.h"
#include "StageFog.h"
using namespace metal;

/// The stage's alpha test, as `materialFragment`'s `materialAlphaTest`.
constant uint fogAlphaTest [[function_constant(0)]];

/// How the second texture goes with the first, as `materialFragment`'s `materialMultitexture`.
constant uint fogMultitexture [[function_constant(1)]];

/// What the fog does: 1 fades the colour, 2 colour and alpha, 3 the alpha, 4 is the fog pass (`PixelFog`).
constant uint fogFade [[function_constant(2)]];

/// A fogged stage's vertex as the vertex stage writes it.
struct MaterialFogVertexOut {
    /// The position in clip space.
    float4 position [[position]];

    /// The first texture's coordinates.
    float2 texture0;

    /// The second texture's coordinates.
    float2 texture1;

    /// The colour and alpha, not yet faded by the fog.
    float4 colour;

    /// The point in the batch's space, which the fog's vectors are worked out for.
    float3 fogPoint;

    /// How far the vertex is in front of a portal view's plane; the rasterizer cuts where it is negative.
    float clipDistance [[clip_distance]] [1];
};

/// A fogged stage's vertex as the rasterizer interpolates it, matched to `MaterialFogVertexOut` by name.
struct MaterialFogFragmentIn {
    /// The position in clip space.
    float4 position [[position]];

    /// The first texture's coordinates.
    float2 texture0;

    /// The second texture's coordinates.
    float2 texture1;

    /// The colour and alpha, not yet faded by the fog.
    float4 colour;

    /// The point in the batch's space.
    float3 fogPoint;
};

/// Vertex stage of a fogged material stage: `materialVertex`'s work, and the point passed on for the fog.
///
/// - vertexID: The vertex's index in `vertices`, from the draw's index buffer.
/// - vertices: The stage's vertices, at buffer index 0 of the argument table.
/// - uniforms: The draw's matrix, at buffer index 1.
/// - Returns: The vertex in clip space with its coordinates, colour, batch-space point and distance from a portal
///   view's plane.
vertex MaterialFogVertexOut materialFogVertex(
    uint vertexID [[vertex_id]], const device MaterialVertex *vertices [[buffer(0)]],
    constant MaterialUniforms &uniforms [[buffer(1)]]) {
    MaterialVertex input = vertices[vertexID];
    MaterialFogVertexOut out;
    out.position = uniforms.clipFromWorld * input.position;
    out.clipDistance[0] = dot(uniforms.clipPlane, float4(input.position.xyz, 1));
    out.texture0 = input.texture0;
    out.texture1 = input.texture1;
    out.colour = input.colour;
    out.fogPoint = input.position.xyz;
    return out;
}

/// Fragment stage of a fogged material stage: the fog's density at the pixel, then the stage faded by it, or
/// the fog pass's colour.
///
/// - in: The interpolated vertex.
/// - texture0: The stage's texture, at texture index 0.
/// - texture1: The second texture, at texture index 1; any texture when there is none.
/// - sampler0: The first texture's sampler, at sampler index 0.
/// - sampler1: The second texture's sampler, at sampler index 1.
/// - window0: Where the first texture lies in `texture0`, at buffer index 2.
/// - window1: Where the second texture lies in `texture1`, at buffer index 3.
/// - program: The draw's stage program, whose fog vectors and viewer depth the stage kernel also read, at
///   buffer index 4.
/// - tables: The stage kernel's tables, whose fog densities start at `stageFogStart`, at buffer index 5.
/// - Returns: The colour that the pipeline blends with what is drawn.
fragment float4 materialFogFragment(
    MaterialFogFragmentIn in [[stage_in]], texture2d<float> texture0 [[texture(0)]],
    texture2d<float> texture1 [[texture(1)]], sampler sampler0 [[sampler(0)]], sampler sampler1 [[sampler(1)]],
    constant TextureWindow &window0 [[buffer(2)]], constant TextureWindow &window1 [[buffer(3)]],
    constant StageProgram &program [[buffer(4)]], const device float *tables [[buffer(5)]]) {
    float density = fogFactor(tables, fogCoordinates(program, in.fogPoint));
    if (fogFade == 4) {
        // RB_FogPass: the fog's colour, modulating *fog, whose texels are white with the density as alpha.
        return float4(in.colour.rgb, in.colour.a * density);
    }
    float4 colour = in.colour;
    float fade = 1 - density;
    if (fogFade == 1) {
        colour.rgb *= fade;
    } else if (fogFade == 2) {
        colour *= fade;
    } else {
        colour.a *= fade;
    }
    return shadedColour(
        colour, in.texture0, in.texture1, texture0, texture1, sampler0, sampler1, window0, window1,
        fogMultitexture, fogAlphaTest);
}
