// SPDX-License-Identifier: GPL-2.0-or-later
//
// Layouts.metal
//
// Reports the layout of every structure in ShaderTypes.h, so that a test can prove each Swift mirror agrees
// (T9.5). It draws nothing and runs only in tests.

#include <metal_stdlib>
#include "ShaderTypes.h"

using namespace metal;

/// Compute stage that writes the size, alignment and field offsets of every shared structure, in bytes.
///
/// One thread writes, for each structure in turn (MaterialVertex, MaterialUniforms, SurfaceVertex,
/// StageModifier, StageBundle, StageProgram, ScreenUniforms, TextureWindow, DeformStep, DeformProgram), its size,
/// its alignment and the offset of each field in declaration order: 74 values in all, StageProgram's fog fields
/// and MaterialUniforms' clip plane last.
///
/// - layout: The values, bound at buffer index 0.
kernel void shaderLayouts(device uint *layout [[buffer(0)]]) {
    layout[0] = sizeof(MaterialVertex);
    layout[1] = alignof(MaterialVertex);
    layout[2] = __builtin_offsetof(MaterialVertex, position);
    layout[3] = __builtin_offsetof(MaterialVertex, texture0);
    layout[4] = __builtin_offsetof(MaterialVertex, texture1);
    layout[5] = __builtin_offsetof(MaterialVertex, colour);
    layout[6] = sizeof(MaterialUniforms);
    layout[7] = alignof(MaterialUniforms);
    layout[8] = __builtin_offsetof(MaterialUniforms, clipFromWorld);
    layout[9] = sizeof(SurfaceVertex);
    layout[10] = alignof(SurfaceVertex);
    layout[11] = __builtin_offsetof(SurfaceVertex, position);
    layout[12] = __builtin_offsetof(SurfaceVertex, normal);
    layout[13] = __builtin_offsetof(SurfaceVertex, texture);
    layout[14] = __builtin_offsetof(SurfaceVertex, lightmap);
    layout[15] = __builtin_offsetof(SurfaceVertex, colour);
    layout[16] = sizeof(StageModifier);
    layout[17] = alignof(StageModifier);
    layout[18] = __builtin_offsetof(StageModifier, values);
    layout[19] = __builtin_offsetof(StageModifier, translation);
    layout[20] = __builtin_offsetof(StageModifier, kind);
    layout[21] = __builtin_offsetof(StageModifier, function);
    layout[22] = sizeof(StageBundle);
    layout[23] = alignof(StageBundle);
    layout[24] = __builtin_offsetof(StageBundle, vectorS);
    layout[25] = __builtin_offsetof(StageBundle, vectorT);
    layout[26] = __builtin_offsetof(StageBundle, coordinates);
    layout[27] = __builtin_offsetof(StageBundle, modifierCount);
    layout[28] = __builtin_offsetof(StageBundle, modifiers);
    layout[29] = sizeof(StageProgram);
    layout[30] = alignof(StageProgram);
    layout[31] = __builtin_offsetof(StageProgram, colourWave);
    layout[32] = __builtin_offsetof(StageProgram, alphaWave);
    layout[33] = __builtin_offsetof(StageProgram, viewOrigin);
    layout[34] = __builtin_offsetof(StageProgram, worldViewOrigin);
    layout[35] = __builtin_offsetof(StageProgram, ambientLight);
    layout[36] = __builtin_offsetof(StageProgram, directedLight);
    layout[37] = __builtin_offsetof(StageProgram, lightDirection);
    layout[38] = __builtin_offsetof(StageProgram, entityScroll);
    layout[39] = __builtin_offsetof(StageProgram, time);
    layout[40] = __builtin_offsetof(StageProgram, identityLight);
    layout[41] = __builtin_offsetof(StageProgram, portalRange);
    layout[42] = __builtin_offsetof(StageProgram, colourKind);
    layout[43] = __builtin_offsetof(StageProgram, colourFunction);
    layout[44] = __builtin_offsetof(StageProgram, alphaKind);
    layout[45] = __builtin_offsetof(StageProgram, alphaFunction);
    layout[46] = __builtin_offsetof(StageProgram, constantColour);
    layout[47] = __builtin_offsetof(StageProgram, entityColour);
    layout[48] = __builtin_offsetof(StageProgram, vertexCount);
    layout[49] = __builtin_offsetof(StageProgram, bundles);
    layout[50] = sizeof(ScreenUniforms);
    layout[51] = alignof(ScreenUniforms);
    layout[52] = __builtin_offsetof(ScreenUniforms, ramp);
    layout[53] = sizeof(TextureWindow);
    layout[54] = alignof(TextureWindow);
    layout[55] = __builtin_offsetof(TextureWindow, transform);
    layout[56] = __builtin_offsetof(TextureWindow, bounds);
    layout[57] = sizeof(DeformStep);
    layout[58] = alignof(DeformStep);
    layout[59] = __builtin_offsetof(DeformStep, values);
    layout[60] = __builtin_offsetof(DeformStep, more);
    layout[61] = __builtin_offsetof(DeformStep, kind);
    layout[62] = __builtin_offsetof(DeformStep, table);
    layout[63] = sizeof(DeformProgram);
    layout[64] = alignof(DeformProgram);
    layout[65] = __builtin_offsetof(DeformProgram, steps);
    layout[66] = __builtin_offsetof(DeformProgram, stepCount);
    layout[67] = __builtin_offsetof(DeformProgram, vertexCount);
    layout[68] = __builtin_offsetof(StageProgram, fogDistance);
    layout[69] = __builtin_offsetof(StageProgram, fogDepth);
    layout[70] = __builtin_offsetof(StageProgram, fogColour);
    layout[71] = __builtin_offsetof(StageProgram, fogEyeDepth);
    layout[72] = __builtin_offsetof(StageProgram, fogKind);
    layout[73] = __builtin_offsetof(MaterialUniforms, clipPlane);
}
