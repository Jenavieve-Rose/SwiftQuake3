// SPDX-License-Identifier: GPL-2.0-or-later
//
// ViewClear.metal
//
// The start of every 3D view (`RB_BeginDrawingView`, tr_backend.c): id cleared the depth, and with `r_fastsky`
// the colour, inside the view's scissor. A Metal pass clears its whole target only, so the encoder draws one
// triangle over the viewport instead, at the far plane, writing depth whatever is there.

#include <metal_stdlib>
using namespace metal;

/// What the clear's vertex stage gives the rasteriser.
struct ViewClearOut {
    /// The position in clip space: the triangle covers the whole viewport at depth 1 and overhangs it.
    float4 position [[position]];
};

/// Vertex stage of the view clear: the three corners of a triangle that covers the viewport, from the vertex
/// number alone (no buffers).
vertex ViewClearOut viewClearVertex(uint vertexID [[vertex_id]]) {
    float2 corner = float2((vertexID << 1) & 2, vertexID & 2);
    ViewClearOut out;
    out.position = float4(corner * 2.0 - 1.0, 1.0, 1.0);
    return out;
}

/// Fragment stage of the view clear: black, the colour id's fast sky cleared to. The pipeline that clears
/// depth alone masks it out.
fragment float4 viewClearFragment(ViewClearOut in [[stage_in]]) {
    return float4(0.0, 0.0, 0.0, 1.0);
}
