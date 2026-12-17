// SPDX-License-Identifier: GPL-2.0-or-later
//
// FogVolume.metal
//
// Volumetric fog's froxel grid (`r_fog 2`, doc D-21): 160 columns by 90 rows across the main view and 64 slices
// along it. `froxelInject` fills each froxel with the optical depth of the fog along its stretch of its column's
// ray, exact through each fog box, and the colour the fog shows there: id's glow plus the fog's colour lit by the
// light grid, the dynamic lights and the sun, each seen through its shadow maps, sampled at a jittered point of the
// stretch and blended with the last frame's grid. `froxelIntegrate` walks each column from the viewer and writes
// the light gathered and id's opacity after each slice. `FroxelReference`, `FroxelLighting` and `FroxelShadows` in
// Swift are the reference (T14F.2); the formulas here keep their order, in safe floating-point mode without
// contraction.

#include <metal_stdlib>
#include "ShaderTypes.h"

#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

#include "FroxelMaths.h"

using namespace metal;

/// Returns the Henyey–Greenstein phase, 1 for even scattering (`FroxelLighting.phase`).
///
/// - cosine: The cosine between the light's travel and the direction to the viewer.
/// - anisotropy: The anisotropy.
static float phase(float cosine, float anisotropy) {
    float denominator = 1 + anisotropy * anisotropy - 2 * anisotropy * cosine;
    return (1 - anisotropy * anisotropy) / (denominator * sqrt(denominator));
}

/// Returns the light grid's light at a point, trilinear as id's model lighting (`FroxelLighting.gridLight`).
///
/// - point: The point.
/// - uniforms: The frame's uniforms, with the grid's place.
/// - grid: The grid's points: light in rgb, w 1 where there is ambient light.
static float3 gridLight(float3 point, constant FroxelUniforms &uniforms, const device float4 *grid) {
    if (uniforms.gridOrigin.w == 0) {
        return float3(0);
    }
    int3 size = int3(uniforms.gridSize.xyz);
    float3 scaled = (point - uniforms.gridOrigin.xyz) * uniforms.gridInverseCell.xyz;
    float3 base = floor(scaled);
    float3 fraction = scaled - base;
    int3 position = int3(0);
    for (int axis = 0; axis < 3; axis++) {
        int whole = int(clamp(base[axis], -1e6f, 1e6f));
        position[axis] = min(max(whole, 0), size[axis] - 1);
        if (position[axis] != whole) {
            fraction[axis] = 0;
        }
    }
    float total = 0;
    float3 sum = float3(0);
    for (int corner = 0; corner < 8; corner++) {
        int3 step = int3(corner & 1, corner >> 1 & 1, corner >> 2 & 1);
        int3 at = position + step;
        if (at.x >= size.x || at.y >= size.y || at.z >= size.z) {
            continue;
        }
        float4 sample = grid[(at.z * size.y + at.y) * size.x + at.x];
        if (sample.w == 0) {
            continue;
        }
        float3 factors = float3(
            step.x == 1 ? fraction.x : 1 - fraction.x, step.y == 1 ? fraction.y : 1 - fraction.y,
            step.z == 1 ? fraction.z : 1 - fraction.z);
        float factor = factors.x * factors.y * factors.z;
        total += factor;
        sum += sample.xyz * factor;
    }
    return total > 0 ? sum / total : float3(0);
}

/// Returns 1 if one of the sun's maps sees a point or the point is outside it; otherwise 0
/// (`FroxelShadows.sunMap`).
///
/// - point: The point.
/// - matrix: The map's matrix from world space to its clip space.
/// - bias: How far past the map's depth the point may lie.
/// - map: The map.
static float sunMap(float3 point, float4x4 matrix, float bias, depth2d<float> map) {
    float4 clip = matrix * float4(point, 1);
    float2 place = float2(clip.x * 0.5f + 0.5f, 0.5f - clip.y * 0.5f);
    if (place.x < 0 || place.y < 0 || place.x >= 1 || place.y >= 1) {
        return 1;
    }
    float size = float(map.get_width());
    uint2 texel = uint2(min(place.x * size, size - 1), min(place.y * size, size - 1));
    return clip.z <= map.read(texel) + bias ? 1 : 0;
}

/// Returns 1 if a light's six-sided map sees a point, or it has none; otherwise 0 (`FroxelShadows.light`).
///
/// - point: The point.
/// - light: The light; its colour's w is its slot, -1 without a map.
/// - uniforms: The frame's uniforms, with the bias and the maps' near distance.
/// - views: The frame's shadow views: the sun's first, then six for each slot.
/// - maps: The lights' maps, six layers a slot.
static float lightShadow(
    float3 point, FroxelLight light, constant FroxelUniforms &uniforms, const device float4x4 *views,
    depth2d_array<float> maps) {
    int slot = int(light.colour.w);
    float3 offset = point - light.origin.xyz;
    if (slot < 0 || all(offset == 0)) {
        return 1;
    }
    float3 size = abs(offset);
    int face;
    if (size.x >= size.y && size.x >= size.z) {
        face = offset.x >= 0 ? 0 : 1;
    } else if (size.y >= size.z) {
        face = offset.y >= 0 ? 2 : 3;
    } else {
        face = offset.z >= 0 ? 4 : 5;
    }
    int layer = 6 * slot + face;
    float4 clip = views[1 + layer] * float4(point, 1);
    float x = clip.x / clip.w * 0.5f + 0.5f;
    float y = 0.5f - clip.y / clip.w * 0.5f;
    float mapped = clip.z / clip.w;
    float side = float(maps.get_width());
    uint2 texel = uint2(min(max(x * side, 0.0f), side - 1), min(max(y * side, 0.0f), side - 1));
    float near = uniforms.shadowBias.w;
    float radius = max(light.origin.w, near * 2);
    float scale = radius / (radius - near);
    float mapDistance = scale * near / max(scale - maps.read(texel, layer), 1e-6f);
    float ownDistance = scale * near / max(scale - mapped, 1e-6f);
    return ownDistance <= mapDistance + uniforms.shadowBias.z ? 1 : 0;
}

/// Returns the light at a point in fog: the grid's, the dynamic lights' and the sun's, weighted
/// (`FroxelLighting.light`).
///
/// - point: The point.
/// - view: The direction from the viewer to the point, of unit length.
/// - uniforms: The frame's uniforms.
/// - lights: The frame's lights.
/// - grid: The light grid's points.
/// - views: The frame's shadow views.
/// - sunWorldMap: The sun's static map.
/// - sunMovingMap: The sun's map of moving things.
/// - lightMaps: The lights' maps.
static float3 froxelLight(
    float3 point, float3 view, constant FroxelUniforms &uniforms, const device FroxelLight *lights,
    const device float4 *grid, const device float4x4 *views, depth2d<float> sunWorldMap,
    depth2d<float> sunMovingMap, depth2d_array<float> lightMaps) {
    float4 weights = uniforms.weights;
    float3 total = gridLight(point, uniforms, grid) * weights.x;
    for (uint index = 0; index < uniforms.counts.y; index++) {
        FroxelLight light = lights[index];
        float3 offset = point - light.origin.xyz;
        float distance = length(offset);
        float radius = light.origin.w;
        if (distance >= radius) {
            continue;
        }
        float held = max(distance, 16.0f);
        float strength = min(16 * radius * radius / (held * held) / 255, 1.0f);
        float reach = distance / radius;
        float edge = max(1 - reach * reach * reach * reach, 0.0f);
        float cosine = distance > 0 ? -dot(offset / distance, view) : 1;
        float3 shining = light.colour.xyz * (strength * (edge * edge) * phase(cosine, weights.w));
        total += shining * (weights.y * lightShadow(point, light, uniforms, views, lightMaps));
    }
    if (uniforms.sunDirection.w != 0) {
        float seen = sunMap(point, uniforms.sunWorld, uniforms.shadowBias.x, sunWorldMap);
        if (seen != 0 && uniforms.sunLight.w != 0) {
            seen = sunMap(point, uniforms.sunMoving, uniforms.shadowBias.y, sunMovingMap);
        }
        float strength = phase(dot(uniforms.sunDirection.xyz, view), weights.w) * seen;
        total += uniforms.sunLight.xyz * (weights.z * strength);
    }
    return total;
}

/// Compute stage that fills one froxel: its optical depth and the colour its fog shows, times the depth.
///
/// One thread a froxel. The last frame's grid is sampled where the froxel's centre was in the last view, and its
/// colour kept by the share in `previousOrigin.w`, when the place is inside that grid and held fog.
///
/// - froxel: The froxel: column, row and slice.
/// - uniforms: The frame's uniforms, at buffer index 0.
/// - fogs: The fogs, at buffer index 1.
/// - lights: The frame's lights, at buffer index 2.
/// - grid: The light grid's points, at buffer index 3.
/// - views: The frame's shadow views, at buffer index 4.
/// - history: The last frame's injected grid, at texture index 0.
/// - sunWorldMap: The sun's static map, at texture index 1; any depth texture without a sun.
/// - sunMovingMap: The sun's map of moving things, at texture index 2.
/// - lightMaps: The lights' maps, at texture index 3; any depth array without them.
/// - injected: This frame's injected grid, written, at texture index 4.
kernel void froxelInject(
    uint3 froxel [[thread_position_in_grid]], constant FroxelUniforms &uniforms [[buffer(0)]],
    const device FroxelFog *fogs [[buffer(1)]], const device FroxelLight *lights [[buffer(2)]],
    const device float4 *grid [[buffer(3)]], const device float4x4 *views [[buffer(4)]],
    texture3d<float> history [[texture(0)]], depth2d<float> sunWorldMap [[texture(1)]],
    depth2d<float> sunMovingMap [[texture(2)]], depth2d_array<float> lightMaps [[texture(3)]],
    texture3d<float, access::write> injected [[texture(4)]]) {
    uint3 size = uint3(injected.get_width(), injected.get_height(), injected.get_depth());
    if (froxel.x >= size.x || froxel.y >= size.y || froxel.z >= size.z) {
        return;
    }
    float count = float(size.z);
    float2 place = (float2(froxel.xy) + 0.5f) / float2(size.xy);
    float x = place.x * 2 - 1;
    float y = 1 - place.y * 2;
    float3 ray =
        uniforms.forward.xyz - uniforms.left.xyz * (x * uniforms.left.w) + uniforms.up.xyz * (y * uniforms.up.w);
    float near = uniforms.origin.w;
    float far = uniforms.forward.w;
    float3 origin = uniforms.origin.xyz;
    float3 start = origin + ray * froxelDepth(float(froxel.z), near, far, count);
    float3 end = origin + ray * froxelDepth(float(froxel.z + 1), near, far, count);
    float depth = 0;
    float3 glow = float3(0);
    float3 albedo = float3(0);
    for (uint index = 0; index < uniforms.counts.x; index++) {
        FroxelFog fog = fogs[index];
        float stretch = fog.colour.w != 0 ? lengthInside(fog.minimum.xyz, fog.maximum.xyz, start, end)
                                          : length(end - start);
        float optical = stretch * fog.minimum.w;
        depth += optical;
        glow += fog.colour.xyz * (optical * fog.maximum.w);
        albedo += fog.colour.xyz * optical;
    }
    if (depth <= 0) {
        injected.write(float4(0), froxel);
        return;
    }
    float3 point = origin + ray * froxelDepth(float(froxel.z) + uniforms.jitter.x, near, far, count);
    float3 light = froxelLight(
        point, normalize(ray), uniforms, lights, grid, views, sunWorldMap, sunMovingMap, lightMaps);
    float3 colour = (glow + albedo * light) / depth;
    if (uniforms.previousOrigin.w > 0) {
        float3 centre = origin + ray * froxelDepth(float(froxel.z) + 0.5f, near, far, count);
        float3 offset = centre - uniforms.previousOrigin.xyz;
        float ahead = dot(offset, uniforms.previousForward.xyz);
        if (ahead > 0) {
            float lastX = -dot(offset, uniforms.previousLeft.xyz) / (ahead * uniforms.previousLeft.w);
            float lastY = dot(offset, uniforms.previousUp.xyz) / (ahead * uniforms.previousUp.w);
            float3 lastPlace =
                float3(lastX * 0.5f + 0.5f, 0.5f - lastY * 0.5f, froxelSlice(ahead, near, far, count) / count);
            if (all(lastPlace >= 0) && all(lastPlace <= 1)) {
                constexpr sampler linear(filter::linear, address::clamp_to_edge);
                float4 last = history.sample(linear, lastPlace);
                if (last.w > 0) {
                    colour = mix(colour, last.xyz / last.w, uniforms.previousOrigin.w);
                }
            }
        }
    }
    injected.write(float4(colour * depth, depth), froxel);
}

/// Compute stage that walks one column from the viewer: the light gathered and the opacity after each slice.
///
/// Each slice adds its colour times the rise in opacity across it, the opacity being id's curve of the optical
/// depth so far, `sqrt(min(depth, 1))` (`R_FogFactor`, `tr_image.c`; `FroxelReference.integrate`).
///
/// - column: The column and row.
/// - injected: This frame's injected grid, at texture index 0.
/// - integrated: The integrated grid, written, at texture index 1.
kernel void froxelIntegrate(
    uint2 column [[thread_position_in_grid]], texture3d<float, access::read> injected [[texture(0)]],
    texture3d<float, access::write> integrated [[texture(1)]]) {
    if (column.x >= integrated.get_width() || column.y >= integrated.get_height()) {
        return;
    }
    float depth = 0;
    float opacity = 0;
    float3 scattered = float3(0);
    for (uint slice = 0; slice < integrated.get_depth(); slice++) {
        uint3 froxel = uint3(column, slice);
        float4 value = injected.read(froxel);
        if (value.w > 0) {
            float next = fogOpacity(depth + value.w);
            scattered += value.xyz / value.w * (next - opacity);
            depth += value.w;
            opacity = next;
        }
        integrated.write(float4(scattered, opacity), froxel);
    }
}
