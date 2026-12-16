// SPDX-License-Identifier: GPL-2.0-or-later
//
// Deform.metal
//
// Vertex deforms on the GPU: the deforms of `RB_DeformTessGeometry` (`tr_shade_calc.c`, `tr_shadows.c`) that move
// each vertex on its own, run in place over a batch's vertices before its stages. The batch-wide values (a wave of
// frequency 0, a move's offset, a planar shadow's light) are worked out on the CPU, so the CPU reference
// (`DeformMaths` in Swift) and this kernel start from the same numbers. Compiled in safe floating-point mode
// without contraction, so each operation rounds as id's single-precision C did; the kernel is held within a
// tolerance of the reference (design doc D-19).

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "StageMaths.h"

#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

using namespace metal;

/// Returns a vertex moved by one deform (one pass of id's loop for that deform).
///
/// - step: The deform.
/// - tables: The wave tables, noise and permutation.
/// - surface: The vertex, as the deforms before this one left it.
static SurfaceVertex deformed(constant DeformStep &step, const device float *tables, SurfaceVertex surface) {
    float3 point = surface.position.xyz;
    float3 normal = surface.normal.xyz;
    switch (step.kind) {
    case 1:
        point = point + normal * step.values.x;
        break;
    case 2: {
        float offset = (point.x + point.y + point.z) * step.more.x;
        float cycles = (step.values.z + offset) + step.more.y * step.values.w;
        int index = truncated(cycles * float(stageTableSize)) & (stageTableSize - 1);
        float scale = step.values.x + tables[step.table * stageTableSize + uint(index)] * step.values.y;
        point = point + normal * scale;
        break;
    }
    case 3: {
        float3 scaled = point * 0.98f;
        float time = step.values.y;
        normal.x += step.values.x * noiseAt4(tables, scaled, time);
        normal.y += step.values.x * noiseAt4(tables, float3(100.0f + scaled.x, scaled.y, scaled.z), time);
        normal.z += step.values.x * noiseAt4(tables, float3(200.0f + scaled.x, scaled.y, scaled.z), time);
        normal = normalizedFast(normal);
        break;
    }
    case 4: {
        // FUNCTABLE_SIZE / (M_PI * 2) as a float (`DeformMaths.bulgeScale`).
        int index = truncated(162.9746551513672f * (surface.texture.x * step.values.x + step.values.z));
        float scale = tables[uint(index & (stageTableSize - 1))] * step.values.y;
        point = point + normal * scale;
        break;
    }
    case 5:
        point = point + step.values.xyz;
        break;
    case 6: {
        float height = dotAsId(point, step.values.xyz) + step.values.w;
        point = point - step.more.xyz * height;
        break;
    }
    default:
        break;
    }
    surface.position = float4(point, 1.0f);
    surface.normal = float4(normal, 0.0f);
    return surface;
}

/// Compute stage that runs a batch's vertex deforms in order over its vertices, one thread for each, in place.
///
/// - vertices: The batch's vertices, in the entity's space, bound at buffer index 0; read and written.
/// - program: The deforms and the vertex count, at index 1.
/// - tables: The wave tables, noise and permutation (`WaveTables`), at index 2.
/// - index: The vertex.
kernel void deformVertices(device SurfaceVertex *vertices [[buffer(0)]],
                           constant DeformProgram &program [[buffer(1)]],
                           const device float *tables [[buffer(2)]],
                           uint index [[thread_position_in_grid]]) {
    if (index >= program.vertexCount) {
        return;
    }
    SurfaceVertex surface = vertices[index];
    for (uint number = 0; number < program.stepCount && number < DEFORM_MAX_STEPS; number++) {
        surface = deformed(program.steps[number], tables, surface);
    }
    vertices[index] = surface;
}
