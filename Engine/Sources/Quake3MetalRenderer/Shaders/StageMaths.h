// SPDX-License-Identifier: GPL-2.0-or-later
//
// StageMaths.h
//
// The arithmetic the stage kernel (Stage.metal) shares with id's C: C's conversions, wave and noise lookups,
// `Q_rsqrt`, and a sum carried exactly where id's C used double. Compiled in safe floating-point mode without
// contraction, so each operation rounds as id's single-precision C did.

#ifndef STAGE_MATHS_H
#define STAGE_MATHS_H

#include <metal_stdlib>

#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

/// The number of entries in each wave table (`FUNCTABLE_SIZE`).
constant int stageTableSize = 1024;

/// Where the noise values start in the table buffer: after the five wave tables.
constant uint stageNoiseStart = 5 * 1024;

/// Where the noise permutation starts: after the 256 noise values.
constant uint stagePermutationStart = 5 * 1024 + 256;

/// Returns a float converted to an int as C converts it: truncated towards zero (`myftol`).
///
/// - value: The number.
static int truncated(float value) {
    return int(value);
}

/// Returns a float converted to a byte as C converts it through `int`: truncated, then the low 8 bits.
///
/// - value: The number.
static uchar byteOf(float value) {
    return uchar(truncated(value) & 0xff);
}

/// Returns a wave's value at a time (`EvalWaveForm` with `WAVEVALUE`).
///
/// - tables: The wave tables.
/// - function: The table: 0 sine to 4 inverse sawtooth.
/// - wave: The base, amplitude, phase and frequency.
/// - time: The material's time in seconds.
static float waveValue(const device float *tables, uint function, float4 wave, float time) {
    int index = truncated((wave.z + time * wave.w) * float(stageTableSize)) & (stageTableSize - 1);
    return wave.x + tables[function * stageTableSize + index] * wave.y;
}

/// Returns one entry of the permutation (`VAL`, `tr_noise.c`).
///
/// - tables: The table buffer.
/// - index: Any number; its low 8 bits pick the entry.
static int permutation(const device float *tables, int index) {
    return int(tables[stagePermutationStart + uint(index & 255)]);
}

/// Returns the noise value at the origin for a whole time and a z of 0 or 1 (`GetNoiseValue(0, 0, z, t)`).
///
/// - tables: The table buffer.
/// - time: The whole part of the time.
/// - z: The third coordinate.
static float noiseValue(const device float *tables, int time, int z) {
    int index = permutation(tables, 0 + permutation(tables, 0 + permutation(tables, z + permutation(tables, time))));
    return tables[stageNoiseStart + uint(index)];
}

/// Returns `a` moved towards `b` by `w`, as id's `LERP`.
///
/// - a: The value at 0.
/// - b: The value at 1.
/// - w: How far to move.
static float lerpAsId(float a, float b, float w) {
    return a * (1.0f - w) + b * w;
}

/// Returns the noise at a time (`R_NoiseGet4f(0, 0, 0, t)`).
///
/// - tables: The table buffer.
/// - time: The time, in the wave's cycles.
static float noiseAt(const device float *tables, float time) {
    int whole = truncated(metal::floor(time));
    float fraction = time - float(whole);
    float values[2];
    for (int step = 0; step < 2; step++) {
        values[step] = lerpAsId(noiseValue(tables, whole + step, 0), noiseValue(tables, whole + step, 1), 0.0f);
    }
    return lerpAsId(values[0], values[1], fraction);
}

/// Returns one over a number's square root as id's bit trick finds it (`Q_rsqrt`, `q_math.c`).
///
/// - number: A positive number.
static float quakeReciprocalSquareRoot(float number) {
    float halved = number * 0.5f;
    uint bits = uint(0x5f3759df) - as_type<uint>(as_type<int>(number) >> 1);
    float guess = as_type<float>(bits);
    return guess * (1.5f - halved * guess * guess);
}

/// Returns the dot product of two vectors, summed in x, y, z order (`DotProduct`).
///
/// - a: The first vector.
/// - b: The second.
static float dotAsId(float3 a, float3 b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

/// Returns a vector scaled to about unit length (`VectorNormalizeFast`).
///
/// - v: The vector.
static float3 normalizedFast(float3 v) {
    return v * quakeReciprocalSquareRoot(dotAsId(v, v));
}

/// Returns `trunc((a + b) × 1024)` with the sum carried exactly, as id's C found it in double.
///
/// The sum is split into its rounded value and the error (Knuth's two-sum); scaling by 1,024 is exact. When the
/// scaled value is not whole the error can't cross a whole number; when it is, the error's whole steps towards
/// zero are added.
///
/// - a: The first number.
/// - b: The second.
static int truncatedExactSum(float a, float b) {
    float sum = a + b;
    float bPart = sum - a;
    float error = (a - (sum - bPart)) + (b - bPart);
    float high = sum * float(stageTableSize);
    float low = error * float(stageTableSize);
    float whole = metal::trunc(high);
    if (whole != high) {
        return truncated(whole);
    }
    // A whole `high` can be far enough out that its spacing passes 1, so the error can carry whole steps.
    if (high > 0 || (high == 0 && low > 0)) {
        return truncated(high) + truncated(metal::floor(low));
    }
    return truncated(high) + truncated(metal::ceil(low));
}

#endif
