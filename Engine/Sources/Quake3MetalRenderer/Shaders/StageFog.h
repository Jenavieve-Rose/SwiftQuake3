// SPDX-License-Identifier: GPL-2.0-or-later
//
// StageFog.h
//
// Fog for the stage kernel: a point's fog coordinates, the fog's density there, and colours faded by it
// (`RB_CalcFogTexCoords` and `RB_CalcModulateColorsByFog`, `tr_shade_calc.c`; `R_FogFactor`, `tr_image.c`).
// `FogVectors` and `FogMaths` in Swift are the reference.

#ifndef STAGE_FOG_H
#define STAGE_FOG_H

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "StageMaths.h"

#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

/// Returns a point's fog coordinates (`RB_CalcFogTexCoords`).
///
/// - program: The stage and scene, with the fog's vectors.
/// - point: The point, in the batch's space.
static inline float2 fogCoordinates(constant StageProgram &program, float3 point) {
    float s = dotAsId(point, program.fogDistance.xyz) + program.fogDistance.w;
    float t = dotAsId(point, program.fogDepth.xyz) + program.fogDepth.w;
    float eye = program.fogEyeDepth;
    if (eye < 0) {
        // id works out 1/32 + 30/32 · t / (t − eyeT) in double; the error in float is far below 10^-4.
        t = t < 1 ? 1.0f / 32 : 1.0f / 32 + metal::precise::divide(30.0f / 32 * t, t - eye);
    } else {
        t = t < 0 ? 1.0f / 32 : 31.0f / 32;
    }
    return float2(s, t);
}

/// Returns the fog's density at a pair of fog coordinates, 0 to 1 (`R_FogFactor`).
///
/// - tables: The table buffer, whose fog densities start at `stageFogStart`.
/// - coordinates: The fog coordinates.
static inline float fogFactor(const device float *tables, float2 coordinates) {
    float s = coordinates.x - 1.0f / 512;
    float t = coordinates.y;
    if (s < 0 || t < 1.0f / 32) {
        return 0;
    }
    if (t < 31.0f / 32) {
        s *= metal::precise::divide(t - 1.0f / 32, 30.0f / 32);
    }
    s = metal::min(s * 8, 1.0f);
    return tables[stageFogStart + uint(truncated(s * 255))];
}

/// Returns a colour faded by the fog at a point (`RB_CalcModulateColorsByFog` and its kin).
///
/// - program: The stage and scene; `fogKind` 1 to 3 says which channels fade.
/// - tables: The table buffer.
/// - colour: The colour.
/// - point: The point, in the batch's space.
static inline uchar4 fogFaded(constant StageProgram &program, const device float *tables, uchar4 colour, float3 point) {
    float fade = 1 - fogFactor(tables, fogCoordinates(program, point));
    uchar4 faded = uchar4(float4(colour) * fade);
    switch (program.fogKind) {
    case 1: return uchar4(faded.xyz, colour.w);
    case 2: return faded;
    default: return uchar4(colour.xyz, faded.w);
    }
}

#endif
