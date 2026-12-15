// SPDX-License-Identifier: GPL-2.0-or-later
//
// Screen.metal
//
// The last pass of every frame: copies the finished frame into the surface it is shown on.
// It applies overbright and gamma (`r_overBrightBits`, `r_gamma`), replacing 1.32b's hardware gamma ramp
// (design doc 6.4, chunk 10.7): each channel's level is looked up in the ramp, as the display's ramp did.

#include <metal_stdlib>
#include "ShaderTypes.h"
using namespace metal;

/// A vertex of the full-screen triangle, as the rasterizer interpolates it.
struct ScreenVertexOut {
    /// The position in clip space: the triangle covers the whole target and overhangs it.
    float4 position [[position]];
};

/// Vertex stage of the screen pass: places one corner of a triangle that covers the whole target.
///
/// Draw it with three vertices and no buffers. Vertex 0 is at clip (-1, -1), vertex 1 at (3, -1) and
/// vertex 2 at (-1, 3), so the target's square lies inside the triangle and every pixel is drawn once.
///
/// - vertexID: Which corner, 0 to 2.
/// - Returns: The corner in clip space, at depth 0.
vertex ScreenVertexOut screenVertex(uint vertexID [[vertex_id]]) {
    float2 corner = float2((vertexID << 1) & 2, vertexID & 2);
    ScreenVertexOut out;
    out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

/// Fragment stage of the screen pass: copies the frame's pixel under this fragment.
///
/// The frame texture is the same size as the target, so the fragment's pixel position reads it directly,
/// with no filtering.
///
/// - in: The fragment; its position's x and y are the pixel's centre in the target, in pixels.
/// - frame: The finished frame, bound at texture index 0 of the pass's argument table.
/// - Returns: The pixel's colour.
/// Fragment stage of the final pass: the frame's pixel under this one, each channel looked up in the display's ramp.
/// Alpha is shown as 1.
///
/// - in: The pixel's position.
/// - frame: The finished frame, read texel for pixel.
/// - uniforms: The display's ramp.
/// - Returns: The colour shown.
fragment float4 screenFragment(
    ScreenVertexOut in [[stage_in]], texture2d<float, access::read> frame [[texture(0)]],
    constant ScreenUniforms &uniforms [[buffer(0)]]) {
    uint3 level = uint3(rint(saturate(frame.read(uint2(in.position.xy)).rgb) * 255.0));
    return float4(uniforms.ramp[level.r], uniforms.ramp[level.g], uniforms.ramp[level.b], 1.0);
}
