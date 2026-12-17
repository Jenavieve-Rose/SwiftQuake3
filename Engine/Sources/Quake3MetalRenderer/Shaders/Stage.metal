// SPDX-License-Identifier: GPL-2.0-or-later
//
// Stage.metal
//
// The stage maths on the GPU: each vertex's colour, alpha and texture coordinates for one stage of a material
// (`ComputeColors` and `ComputeTexCoords`, `tr_shade.c`, with `tr_shade_calc.c` and `tr_noise.c`). Waves read the
// same 1,024-entry tables id's code read, filled on the CPU (`WaveTables`). `StageMaths` in Swift is the reference
// this kernel is tested against (T9.4): within 1/255 for colours and 10^-4 for coordinates.
//
// The file is compiled in safe floating-point mode without contraction, so each operation rounds as id's C did
// in single precision. Where id's C worked in double (the turbulence index), the sum is carried exactly in two
// floats. In a fog, a blending stage's colours fade by the fog's density, and the fog pass draws the fog itself
// (`RB_CalcFogTexCoords`, `R_FogFactor`, `RB_FogPass`).

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "StageMaths.h"
#include "StageFog.h"

#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

using namespace metal;

/// Returns the vertex's colour before the alpha generator (the `rgbGen` switch of `ComputeColors`).
///
/// - program: The stage and scene.
/// - tables: The table buffer.
/// - surface: The vertex.
static uchar4 stageColour(constant StageProgram &program, const device float *tables, SurfaceVertex surface) {
    float scale = program.identityLight;
    switch (program.colourKind) {
    case 0: return uchar4(255);
    case 1: return uchar4(byteOf(255.0f * scale));
    case 2: {
        // RB_CalcDiffuseColor.
        float incoming = dotAsId(surface.normal.xyz, program.lightDirection.xyz);
        if (incoming <= 0) {
            float3 ambient = program.ambientLight.xyz;
            return uchar4(byteOf(ambient.x), byteOf(ambient.y), byteOf(ambient.z), 255);
        }
        uchar4 lit = uchar4(255);
        for (int channel = 0; channel < 3; channel++) {
            int level = truncated(program.ambientLight[channel] + incoming * program.directedLight[channel]);
            lit[channel] = uchar(min(level, 255));
        }
        return lit;
    }
    case 3: return surface.colour;
    case 4: return program.constantColour;
    case 5:
        if (scale == 1) {
            return surface.colour;
        }
        return uchar4(byteOf(float(surface.colour.x) * scale), byteOf(float(surface.colour.y) * scale),
                      byteOf(float(surface.colour.z) * scale), surface.colour.w);
    case 6: {
        uchar3 inverse = uchar3(255) - surface.colour.xyz;
        if (scale == 1) {
            return uchar4(inverse, 0);
        }
        return uchar4(byteOf(float(inverse.x) * scale), byteOf(float(inverse.y) * scale),
                      byteOf(float(inverse.z) * scale), 0);
    }
    case 7:
    case 8: {
        // RB_CalcWaveColor.
        float4 wave = program.colourWave;
        float glow;
        if (program.colourKind == 8) {
            glow = wave.x + noiseAt(tables, (program.time + wave.z) * wave.w) * wave.y;
        } else {
            glow = waveValue(tables, program.colourFunction, wave, program.time) * scale;
        }
        if (glow < 0) {
            glow = 0;
        } else if (glow > 1) {
            glow = 1;
        }
        uchar level = byteOf(255.0f * glow);
        return uchar4(level, level, level, 255);
    }
    case 9: return program.entityColour;
    default: return uchar4(255) - program.entityColour;
    }
}

/// Returns a vertex's highlight as an alpha (`RB_CalcSpecularAlpha`).
///
/// - program: The stage and scene.
/// - surface: The vertex.
static uchar specularAlpha(constant StageProgram &program, SurfaceVertex surface) {
    float3 point = surface.position.xyz;
    float3 normal = surface.normal.xyz;
    float3 lightDirection = normalizedFast(float3(-960, 1980, 96) - point);
    float d = dotAsId(normal, lightDirection);
    float3 reflected = normal * 2 * d - lightDirection;
    float3 viewer = program.viewOrigin.xyz - point;
    float inverseLength = quakeReciprocalSquareRoot(dotAsId(viewer, viewer));
    float l = dotAsId(reflected, viewer) * inverseLength;
    if (l < 0) {
        return 0;
    }
    l *= l;
    l *= l;
    return uchar(min(truncated(l * 255), 255));
}

/// Returns the vertex's alpha, or `colour`'s when the generator keeps it (the `alphaGen` switch).
///
/// - program: The stage and scene.
/// - tables: The table buffer.
/// - surface: The vertex.
/// - colour: The colour the colour generator made.
static uchar stageAlpha(constant StageProgram &program, const device float *tables, SurfaceVertex surface,
                        uchar4 colour) {
    switch (program.alphaKind) {
    case 0: return colour.w;
    case 1: return 255;
    case 2: return program.constantColour.w;
    case 3: {
        // RB_CalcWaveAlpha with EvalWaveFormClamped.
        float glow = waveValue(tables, program.alphaFunction, program.alphaWave, program.time);
        if (glow < 0) {
            glow = 0;
        } else if (glow > 1) {
            glow = 1;
        }
        return byteOf(255 * glow);
    }
    case 4: return specularAlpha(program, surface);
    case 5: return program.entityColour.w;
    case 6: return 255 - program.entityColour.w;
    case 7: return surface.colour.w;
    case 8: return 255 - surface.colour.w;
    default: {
        float3 offset = surface.position.xyz - program.worldViewOrigin.xyz;
        float distance = precise::divide(precise::sqrt(dotAsId(offset, offset)), program.portalRange);
        if (distance < 0) {
            return 0;
        }
        if (distance > 1) {
            return 255;
        }
        return byteOf(distance * 255);
    }
    }
}

/// Returns coordinates multiplied by a matrix and moved (`RB_CalcTransformTexCoords`).
///
/// - point: The coordinates.
/// - matrix: m00, m01, m10 and m11.
/// - translation: What is added.
static float2 transformed(float2 point, float4 matrix, float2 translation) {
    return float2(point.x * matrix.x + point.y * matrix.z + translation.x,
                  point.x * matrix.y + point.y * matrix.w + translation.y);
}

/// Returns the fraction a scroll has moved by at a time (`RB_CalcScrollTexCoords`).
///
/// - speed: The speeds of s and t.
/// - time: The material's time.
static float2 scrolled(float2 speed, float time) {
    float2 moved = speed * time;
    return moved - floor(moved);
}

/// Returns coordinates after one modifier (the `tcMod` switch of `ComputeTexCoords`).
///
/// - program: The stage and scene.
/// - tables: The table buffer.
/// - modifier: The modifier.
/// - point: The coordinates before it.
/// - surface: The vertex, for turbulence.
static float2 modified(constant StageProgram &program, const device float *tables, StageModifier modifier,
                       float2 point, SurfaceVertex surface) {
    float time = program.time;
    float4 values = modifier.values;
    switch (modifier.kind) {
    case 1: {
        // RB_CalcTurbulentTexCoords: id's C finds the index in double.
        float now = values.z + time * values.w;
        float3 position = surface.position.xyz;
        int sIndex = truncatedExactSum((position.x + position.z) * (1.0f / 1024.0f), now);
        int tIndex = truncatedExactSum(position.y * (1.0f / 1024.0f), now);
        return float2(point.x + tables[sIndex & (stageTableSize - 1)] * values.y,
                      point.y + tables[tIndex & (stageTableSize - 1)] * values.y);
    }
    case 2: return point * values.xy;
    case 3: return point + scrolled(values.xy, time);
    case 4: {
        // RB_CalcStretchTexCoords.
        float p = precise::divide(1.0f, waveValue(tables, modifier.function, values, time));
        float offset = 0.5f - 0.5f * p;
        return transformed(point, float4(p, 0, 0, p), float2(offset));
    }
    case 5: return transformed(point, values, modifier.translation);
    case 6: {
        // RB_CalcRotateTexCoords.
        float degrees = -values.x * time;
        int index = truncated(degrees * (float(stageTableSize) / 360.0f));
        float sine = tables[index & (stageTableSize - 1)];
        float cosine = tables[(index + stageTableSize / 4) & (stageTableSize - 1)];
        float2 translation = float2(0.5f - 0.5f * cosine + 0.5f * sine, 0.5f - 0.5f * sine - 0.5f * cosine);
        return transformed(point, float4(cosine, sine, -sine, cosine), translation);
    }
    default: return point + scrolled(program.entityScroll, time);
    }
}

/// Returns a vertex's coordinates before modifiers (the `tcGen` switch).
///
/// - program: The stage and scene.
/// - bundle: The bundle.
/// - surface: The vertex.
static float2 generated(constant StageProgram &program, constant StageBundle &bundle, SurfaceVertex surface) {
    float3 point = surface.position.xyz;
    switch (bundle.coordinates) {
    case 1: return surface.texture;
    case 2: return surface.lightmap;
    case 3: return float2(dotAsId(point, bundle.vectorS.xyz), dotAsId(point, bundle.vectorT.xyz));
    default: {
        // RB_CalcEnvironmentTexCoords.
        float3 viewer = normalizedFast(program.viewOrigin.xyz - point);
        float3 normal = surface.normal.xyz;
        float d = dotAsId(normal, viewer);
        float3 reflected = normal * 2 * d - viewer;
        return float2(0.5f + reflected.y * 0.5f, 0.5f - reflected.z * 0.5f);
    }
    }
}

/// Compute stage that works out one vertex of a stage: its colour, alpha and both textures' coordinates.
///
/// One thread a vertex; threads past `program.vertexCount` do nothing. The position is copied; a bundle whose
/// coordinates come from nowhere leaves its own and the next bundle's coordinates at 0.
///
/// - vertices: The surface's vertices, bound at buffer index 0.
/// - program: The stage and scene, at index 1.
/// - tables: The five wave tables, the noise values and the permutation (`WaveTables.packed`), at index 2.
/// - outputs: One output for each vertex, at index 3.
/// - index: The vertex's number.
kernel void stageVertices(const device SurfaceVertex *vertices [[buffer(0)]],
                          constant StageProgram &program [[buffer(1)]],
                          const device float *tables [[buffer(2)]],
                          device MaterialVertex *outputs [[buffer(3)]],
                          uint index [[thread_position_in_grid]]) {
    if (index >= program.vertexCount) {
        return;
    }
    SurfaceVertex surface = vertices[index];
    MaterialVertex output;
    output.position = surface.position;
    if (program.fogKind == 4) {
        // RB_FogPass; with fog at each pixel, materialFogFragment works the coordinates out itself.
        output.texture0 = program.fogPerPixel != 0 ? float2(0) : fogCoordinates(program, surface.position.xyz);
        output.texture1 = float2(0);
        output.colour = float4(program.fogColour) / 255.0f;
        outputs[index] = output;
        return;
    }
    uchar4 colour = stageColour(program, tables, surface);
    colour.w = stageAlpha(program, tables, surface, colour);
    if (program.fogKind != 0 && program.fogPerPixel == 0) {
        colour = fogFaded(program, tables, colour, surface.position.xyz);
    }
    float2 coordinates[2] = { float2(0), float2(0) };
    for (int number = 0; number < 2; number++) {
        constant StageBundle &bundle = program.bundles[number];
        if (bundle.coordinates == 0) {
            break;
        }
        float2 point = generated(program, bundle, surface);
        for (uint modifier = 0; modifier < bundle.modifierCount; modifier++) {
            point = modified(program, tables, bundle.modifiers[modifier], point, surface);
        }
        coordinates[number] = point;
    }
    output.texture0 = coordinates[0];
    output.texture1 = coordinates[1];
    output.colour = float4(colour) / 255.0f;
    outputs[index] = output;
}
