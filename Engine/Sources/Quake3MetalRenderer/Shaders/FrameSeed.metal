// SPDX-License-Identifier: GPL-2.0-or-later
//
// FrameSeed.metal
//
// The start of every render pass with multisampling: the samples live only in tile memory and start undefined,
// while a Quake frame starts from the last one's picture, as id's did. One triangle over the whole target copies
// the latest resolved picture into every sample of each pixel.

#include <metal_stdlib>
using namespace metal;

/// What the seed's vertex stage gives the rasteriser.
struct FrameSeedOut {
    /// The position in clip space: the triangle covers the whole target and overhangs it.
    float4 position [[position]];
};

/// Vertex stage of the seed: the three corners of a triangle that covers the target, from the vertex number
/// alone (no buffers).
vertex FrameSeedOut frameSeedVertex(uint vertexID [[vertex_id]]) {
    float2 corner = float2((vertexID << 1) & 2, vertexID & 2);
    FrameSeedOut out;
    out.position = float4(corner * 2.0 - 1.0, 1.0, 1.0);
    return out;
}

/// Fragment stage of the seed: the latest picture's pixel under the fragment, unfiltered, written to all its
/// samples.
fragment float4 frameSeedFragment(FrameSeedOut in [[stage_in]], texture2d<float, access::read> frame [[texture(0)]]) {
    return frame.read(uint2(in.position.xy));
}
