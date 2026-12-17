// SPDX-License-Identifier: GPL-2.0-or-later
//
// FroxelMaths.h
//
// The maths volumetric fog's kernels (`FogVolume.metal`) and the surfaces that read the volume
// (`MaterialVolume.metal`) share: the froxel grid's slices, the length of a ray inside a fog box and id's opacity
// curve. `FroxelGrid` and `FogVolumeMaths` in Swift are the reference. Files that include it compile in safe
// floating-point mode without contraction, as the reference's order needs.

#ifndef FROXEL_MATHS_H
#define FROXEL_MATHS_H

#include <metal_stdlib>

/// Returns the depth of a slice boundary: even in depth up to `near`, even in its logarithm beyond
/// (`FroxelGrid.depth(ofSlice:)`).
///
/// - slice: The boundary, 0 to `count`.
/// - near: Where slice 0 ends.
/// - far: Where the last slice ends.
/// - count: The number of slices.
static inline float froxelDepth(float slice, float near, float far, float count) {
    if (slice <= 1) {
        return slice * near;
    }
    return near * metal::exp2((slice - 1) / (count - 1) * metal::log2(far / near));
}

/// Returns the slice coordinate of a depth, held from 0 to `count` (`FroxelGrid.slice(ofDepth:)`).
///
/// - depth: The depth along the view's forward axis.
/// - near: Where slice 0 ends.
/// - far: Where the last slice ends.
/// - count: The number of slices.
static inline float froxelSlice(float depth, float near, float far, float count) {
    if (depth <= near) {
        return metal::max(depth, 0.0f) / near;
    }
    return metal::min(1 + (count - 1) * (metal::log2(depth / near) / metal::log2(far / near)), count);
}

/// Returns the length of the part of a segment inside a box (`FogVolumeMaths.lengthInside`).
///
/// - minimum: The box's lowest corner.
/// - maximum: Its highest corner.
/// - start: The segment's start.
/// - end: Its end.
static inline float lengthInside(
    metal::float3 minimum, metal::float3 maximum, metal::float3 start, metal::float3 end) {
    metal::float3 direction = end - start;
    float nearest = 0;
    float farthest = 1;
    for (int axis = 0; axis < 3; axis++) {
        if (direction[axis] == 0) {
            if (start[axis] < minimum[axis] || start[axis] > maximum[axis]) {
                return 0;
            }
            continue;
        }
        float first = (minimum[axis] - start[axis]) / direction[axis];
        float second = (maximum[axis] - start[axis]) / direction[axis];
        nearest = metal::max(nearest, metal::min(first, second));
        farthest = metal::min(farthest, metal::max(first, second));
    }
    return farthest > nearest ? (farthest - nearest) * metal::length(direction) : 0;
}

/// Returns id's opacity of fog for an optical depth: `sqrt(min(depth, 1))` (`R_FogFactor`, `tr_image.c`;
/// `FogVolumeMaths.opacity(of:)`).
///
/// - depth: The optical depth, the distance through each fog over its distance to opaque, summed.
static inline float fogOpacity(float depth) {
    return metal::sqrt(metal::min(metal::max(depth, 0.0f), 1.0f));
}

#endif
