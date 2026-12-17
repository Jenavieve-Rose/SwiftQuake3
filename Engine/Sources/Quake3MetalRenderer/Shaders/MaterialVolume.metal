// SPDX-License-Identifier: GPL-2.0-or-later
//
// MaterialVolume.metal
//
// A material stage in the main view under volumetric fog (`r_fog 2`, doc D-21): the fog between the viewer and
// each pixel comes from the froxel volume (`FogVolume.metal`) instead of id's one fog. The pixel's opacity is
// exact: its ray from the viewer is cut against every fog box, as `r_fog 1` does for one, and id's curve is taken
// of the sum. Its colour is the volume's: the light the grid gathered up to the pixel's depth over the grid's
// opacity there, which falls back to the fogs' own colours, weighted by their share of the ray, where the grid
// holds next to no fog. A fading stage fades its colour by the opacity as `MaterialFog.metal` does with id's
// density; the volume's fog pass draws the colour with the opacity as its alpha, as id's `RB_FogPass` blends.
// `FroxelReference.surfaceFog(screen:depth:uniforms:fogs:gathered:)` in Swift is the reference.

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "MaterialShading.h"

#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

#include "FroxelMaths.h"

using namespace metal;

/// The stage's alpha test, as `materialFragment`'s `materialAlphaTest`.
constant uint volumeAlphaTest [[function_constant(0)]];

/// How the second texture goes with the first, as `materialFragment`'s `materialMultitexture`.
constant uint volumeMultitexture [[function_constant(1)]];

/// What the fog does: 1 fades the colour, 2 colour and alpha, 3 the alpha, 4 is the fog pass (`PixelFog`).
constant uint volumeFade [[function_constant(2)]];

/// How much optical depth the fogs' own colours count for against the grid's opacity
/// (`FroxelReference.colourWeight`).
constant float volumeColourWeight = 0.01f;

/// A stage's vertex in volumetric fog as the vertex stage writes it.
struct MaterialVolumeVertexOut {
    /// The position in clip space.
    float4 position [[position]];

    /// The first texture's coordinates.
    float2 texture0;

    /// The second texture's coordinates.
    float2 texture1;

    /// The colour and alpha, not yet faded by the fog.
    float4 colour;

    /// The position's clip-space x, y and w, which the rasterizer interpolates exactly in perspective.
    float3 volumePlace;

    /// How far the vertex is in front of a portal view's plane; the rasterizer cuts where it is negative.
    float clipDistance [[clip_distance]] [1];
};

/// A stage's vertex in volumetric fog as the rasterizer interpolates it, matched to `MaterialVolumeVertexOut` by
/// name.
struct MaterialVolumeFragmentIn {
    /// The position in clip space.
    float4 position [[position]];

    /// The first texture's coordinates.
    float2 texture0;

    /// The second texture's coordinates.
    float2 texture1;

    /// The colour and alpha, not yet faded by the fog.
    float4 colour;

    /// The pixel's clip-space x, y and w.
    float3 volumePlace;
};

/// Vertex stage of a material stage in volumetric fog: `materialVertex`'s work, and the clip-space place passed
/// on for the fog.
///
/// - vertexID: The vertex's index in `vertices`, from the draw's index buffer.
/// - vertices: The stage's vertices, at buffer index 0 of the argument table.
/// - uniforms: The draw's matrix, at buffer index 1.
/// - Returns: The vertex in clip space with its coordinates, colour, clip-space place and distance from a portal
///   view's plane.
vertex MaterialVolumeVertexOut materialVolumeVertex(
    uint vertexID [[vertex_id]], const device MaterialVertex *vertices [[buffer(0)]],
    constant MaterialUniforms &uniforms [[buffer(1)]]) {
    MaterialVertex input = vertices[vertexID];
    MaterialVolumeVertexOut out;
    out.position = uniforms.clipFromWorld * input.position;
    out.clipDistance[0] = dot(uniforms.clipPlane, float4(input.position.xyz, 1));
    out.texture0 = input.texture0;
    out.texture1 = input.texture1;
    out.colour = input.colour;
    out.volumePlace = out.position.xyw;
    return out;
}

/// Returns the fog between the viewer and a pixel: its colour in rgb and its opacity in w
/// (`FroxelReference.surfaceFog`).
///
/// - place: The pixel's clip-space x, y and w.
/// - volume: The frame's froxel uniforms, with the view.
/// - fogs: The world's fogs, `volume.counts.x` of them.
/// - grid: The integrated grid: after each slice, the light gathered and the opacity.
/// - gridSampler: A linear sampler that clamps to the grid's edges.
static float4 surfaceFog(
    float3 place, constant FroxelUniforms &volume, const device FroxelFog *fogs, texture3d<float> grid,
    sampler gridSampler) {
    float depth = place.z;
    float2 screen = place.xy / depth;
    float3 eye = volume.origin.xyz;
    float3 ray = volume.forward.xyz - volume.left.xyz * (screen.x * volume.left.w)
        + volume.up.xyz * (screen.y * volume.up.w);
    float3 point = eye + ray * depth;
    float optical = 0;
    float3 coloured = float3(0);
    for (uint index = 0; index < volume.counts.x; index++) {
        FroxelFog fog = fogs[index];
        float inside = fog.colour.w != 0 ? lengthInside(fog.minimum.xyz, fog.maximum.xyz, eye, point)
                                         : length(point - eye);
        float part = inside * fog.minimum.w;
        optical += part;
        coloured += fog.colour.rgb * part;
    }
    if (optical <= 0) {
        return float4(0);
    }
    float count = float(grid.get_depth());
    float slice = froxelSlice(depth, volume.origin.w, volume.forward.w, count);
    // The grid holds what was gathered by the end of each slice: slice n's texel centre is at coordinate n + 1.
    float3 coordinates = float3(screen.x * 0.5f + 0.5f, 0.5f - screen.y * 0.5f, max(slice - 0.5f, 0.5f) / count);
    float4 gathered = grid.sample(gridSampler, coordinates) * min(slice, 1.0f);
    float3 colour = (gathered.rgb + coloured / optical * volumeColourWeight) / (gathered.a + volumeColourWeight);
    return float4(colour, fogOpacity(optical));
}

/// Fragment stage of a material stage in volumetric fog: the fog between the viewer and the pixel, then the
/// stage faded by its opacity, or the fog pass's colour.
///
/// - in: The interpolated vertex.
/// - texture0: The stage's texture, at texture index 0.
/// - texture1: The second texture, at texture index 1; any texture when there is none.
/// - grid: The froxel volume's integrated grid, at texture index 2.
/// - sampler0: The first texture's sampler, at sampler index 0.
/// - sampler1: The second texture's sampler, at sampler index 1.
/// - gridSampler: The grid's linear sampler, clamped to its edges, at sampler index 2.
/// - window0: Where the first texture lies in `texture0`, at buffer index 2.
/// - window1: Where the second texture lies in `texture1`, at buffer index 3.
/// - volume: The frame's froxel uniforms, at buffer index 4.
/// - fogs: The world's fogs, at buffer index 5.
/// - Returns: The colour that the pipeline blends with what is drawn.
fragment float4 materialVolumeFragment(
    MaterialVolumeFragmentIn in [[stage_in]], texture2d<float> texture0 [[texture(0)]],
    texture2d<float> texture1 [[texture(1)]], texture3d<float> grid [[texture(2)]],
    sampler sampler0 [[sampler(0)]], sampler sampler1 [[sampler(1)]], sampler gridSampler [[sampler(2)]],
    constant TextureWindow &window0 [[buffer(2)]], constant TextureWindow &window1 [[buffer(3)]],
    constant FroxelUniforms &volume [[buffer(4)]], const device FroxelFog *fogs [[buffer(5)]]) {
    float4 fog = surfaceFog(in.volumePlace, volume, fogs, grid, gridSampler);
    if (volumeFade == 4) {
        return fog;
    }
    float4 colour = in.colour;
    float fade = 1 - fog.w;
    if (volumeFade == 1) {
        colour.rgb *= fade;
    } else if (volumeFade == 2) {
        colour *= fade;
    } else {
        colour.a *= fade;
    }
    return shadedColour(
        colour, in.texture0, in.texture1, texture0, texture1, sampler0, sampler1, window0, window1,
        volumeMultitexture, volumeAlphaTest);
}
