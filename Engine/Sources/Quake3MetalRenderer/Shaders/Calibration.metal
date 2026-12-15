// SPDX-License-Identifier: GPL-2.0-or-later
//
// Calibration.metal
//
// The calibration scene (chunk 9.2, test T9.1): flat objects drawn with the renderer's axes, depth, winding
// and texture origin, each writing its number into an identifier target so that a test can see which object
// covers which pixel. Swift mirrors both structures (CalibrationTypes.swift); calibrationLayout reports their
// layout so a test can prove the two sides agree.

#include <metal_stdlib>
using namespace metal;

/// One corner of a calibration object, as Swift's `CalibrationVertex` writes it.
struct CalibrationVertex {
    /// The corner's position: world units for the 3D scene, pixels for the 2D one; w is 1.
    float4 position;

    /// The texture coordinate: s across, t down; (0, 0) is the first texel of the image's top row.
    float2 textureCoordinate;

    /// The number of the object the corner belongs to, written into the identifier target; never 0.
    uint objectID;

    /// Unused; keeps the structure a multiple of 16 bytes.
    uint padding;
};

/// What every corner of one draw shares, as Swift's `CalibrationUniforms` writes it.
struct CalibrationUniforms {
    /// The matrix from the corner's space to clip space: projection times view, or the 2D screen matrix.
    float4x4 clipFromObject;
};

/// A calibration corner after the vertex stage.
struct CalibrationVaryings {
    /// The position in clip space.
    float4 position [[position]];

    /// The texture coordinate, interpolated.
    float2 textureCoordinate;

    /// The object's number, the same at every corner.
    uint objectID [[flat]];
};

/// The two targets the calibration fragment stage writes.
struct CalibrationOutput {
    /// The texture's colour at the fragment, into colour attachment 0.
    float4 colour [[color(0)]];

    /// The object's number, into the 32-bit unsigned identifier attachment 1.
    uint objectID [[color(1)]];
};

/// Vertex stage of the calibration scene: moves one corner into clip space.
///
/// - vertexID: The corner's index in `vertices`, counting from the start of the buffer.
/// - vertices: Every corner of the scene, bound at buffer index 0.
/// - uniforms: The draw's matrix, bound at buffer index 1.
/// - Returns: The corner in clip space, with its texture coordinate and object number.
vertex CalibrationVaryings calibrationVertex(
    uint vertexID [[vertex_id]],
    const device CalibrationVertex *vertices [[buffer(0)]],
    constant CalibrationUniforms &uniforms [[buffer(1)]]
) {
    CalibrationVertex corner = vertices[vertexID];
    CalibrationVaryings out;
    out.position = uniforms.clipFromObject * corner.position;
    out.textureCoordinate = corner.textureCoordinate;
    out.objectID = corner.objectID;
    return out;
}

/// Fragment stage of the calibration scene: the texel under the fragment and the object's number.
///
/// The texture is read with nearest filtering and clamped edges, so each texel covers a sharp block of pixels.
///
/// - in: The interpolated corner.
/// - image: The calibration image, bound at texture index 0.
/// - Returns: The colour and the object's number.
fragment CalibrationOutput calibrationFragment(CalibrationVaryings in [[stage_in]], texture2d<float> image [[texture(0)]]) {
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    CalibrationOutput out;
    out.colour = image.sample(nearest, in.textureCoordinate);
    out.objectID = in.objectID;
    return out;
}

/// Compute stage that writes the layout of the calibration structures, for the Swift mirror's test.
///
/// One thread writes, in order: the vertex's size, alignment and four field offsets, then the uniforms'
/// size, alignment and one field offset, all in bytes.
///
/// - layout: Nine 32-bit values, bound at buffer index 0.
kernel void calibrationLayout(device uint *layout [[buffer(0)]]) {
    layout[0] = sizeof(CalibrationVertex);
    layout[1] = alignof(CalibrationVertex);
    layout[2] = __builtin_offsetof(CalibrationVertex, position);
    layout[3] = __builtin_offsetof(CalibrationVertex, textureCoordinate);
    layout[4] = __builtin_offsetof(CalibrationVertex, objectID);
    layout[5] = __builtin_offsetof(CalibrationVertex, padding);
    layout[6] = sizeof(CalibrationUniforms);
    layout[7] = alignof(CalibrationUniforms);
    layout[8] = __builtin_offsetof(CalibrationUniforms, clipFromObject);
}
