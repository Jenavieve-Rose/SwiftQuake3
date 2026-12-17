// SPDX-License-Identifier: GPL-2.0-or-later
//
// FogShadow.metal
//
// The shadow maps of volumetric fog (doc D-21), all depth only: their pipelines have no fragment stage.
//
// - The sun's static map: the world's casters, drawn once when a map loads, along the sun's parallel light.
// - The sun's map of moving things: the frame's entity batches, around the viewer, each frame.
// - The lights' maps: six faces for each shadowed light, layers 6 × light to 6 × light + 5 of one array, drawn each
//   frame in one pass. A draw is instanced six times, once for each face, and the instance number picks the layer.
//
// The frame's views are one array of matrices (`views`): the sun's map of moving things at 0, then each light's
// faces, so layer n is drawn with view n + 1.

#include <metal_stdlib>
#include "ShaderTypes.h"
using namespace metal;

/// What a light's vertex stages give the rasteriser: a position in the face's clip space and the layer to draw in.
struct LightShadowOut {
    /// The position in the face's clip space.
    float4 position [[position]];

    /// The layer of the lights' map array: 6 × light + face.
    uint layer [[render_target_array_index]];
};

/// Vertex stage of the sun's static map: one corner of the world's casters.
///
/// - points: the casters' corners in world units, w 1 (buffer 0).
/// - projection: the map's clip-from-world matrix in `clipFromWorld` (buffer 1).
/// Returns the corner in the map's clip space.
vertex float4 sunWorldVertex(uint vertexID [[vertex_id]], const device float4 *points [[buffer(0)]],
                             constant MaterialUniforms &projection [[buffer(1)]]) {
    return projection.clipFromWorld * points[vertexID];
}

/// Vertex stage of the sun's map of moving things: one vertex of a caster's batch.
///
/// - vertices: the batch's vertices in the frame, in the entity's space, after any deform (buffer 0).
/// - model: the matrix from the entity's space to world space in `clipFromWorld` (buffer 1).
/// - views: the frame's shadow views; the map's is at 0 (buffer 2).
/// Returns the vertex in the map's clip space.
vertex float4 sunCasterVertex(uint vertexID [[vertex_id]], const device SurfaceVertex *vertices [[buffer(0)]],
                              constant MaterialUniforms &model [[buffer(1)]],
                              constant float4x4 *views [[buffer(2)]]) {
    return views[0] * (model.clipFromWorld * vertices[vertexID].position);
}

/// Vertex stage of the lights' maps for the world: one corner of the world's casters, on one face.
///
/// - instanceID: the layer, 6 × light + face, from the draw's base instance and its six instances.
/// - points: the casters' corners in world units, w 1 (buffer 0).
/// - views: the frame's shadow views; layer n's is at n + 1 (buffer 2).
/// Returns the corner in the face's clip space, and the layer.
vertex LightShadowOut lightWorldVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                       const device float4 *points [[buffer(0)]],
                                       constant float4x4 *views [[buffer(2)]]) {
    return { views[instanceID + 1] * points[vertexID], instanceID };
}

/// Vertex stage of the lights' maps for moving things: one vertex of a caster's batch, on one face.
///
/// - instanceID: the layer, 6 × light + face, from the draw's base instance and its six instances.
/// - vertices: the batch's vertices in the frame, in the entity's space, after any deform (buffer 0).
/// - model: the matrix from the entity's space to world space in `clipFromWorld` (buffer 1).
/// - views: the frame's shadow views; layer n's is at n + 1 (buffer 2).
/// Returns the vertex in the face's clip space, and the layer.
vertex LightShadowOut lightCasterVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                        const device SurfaceVertex *vertices [[buffer(0)]],
                                        constant MaterialUniforms &model [[buffer(1)]],
                                        constant float4x4 *views [[buffer(2)]]) {
    return { views[instanceID + 1] * (model.clipFromWorld * vertices[vertexID].position), instanceID };
}
