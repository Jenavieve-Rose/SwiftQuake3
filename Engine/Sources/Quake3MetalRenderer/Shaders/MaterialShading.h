// SPDX-License-Identifier: GPL-2.0-or-later
//
// MaterialShading.h
//
// The part of a material stage's fragment that `materialFragment` (Material.metal) and `materialFogFragment`
// (MaterialFog.metal) share: the stage's texture times its colour, a second texture combined, and the alpha test
// (`R_DrawElements` after `GL_State` and `GL_TexEnv`, `tr_shade.c`, `tr_backend.c`).

#ifndef MATERIAL_SHADING_H
#define MATERIAL_SHADING_H

#include <metal_stdlib>
#include "ShaderTypes.h"

/// Returns coordinates in the texture's own space as coordinates in the texture it is drawn from.
///
/// - point: The coordinates.
/// - window: Where the texture lies; the identity for a texture of its own.
/// - Returns: The coordinates clamped to the window's bounds, then scaled and moved.
static inline float2 windowed(float2 point, constant TextureWindow &window) {
    return metal::clamp(point, window.bounds.xy, window.bounds.zw) * window.transform.xy + window.transform.zw;
}

/// Returns a stage's colour at a fragment: the texture times the colour, the second texture combined; drops the
/// fragment when the alpha test fails.
///
/// `GL_MODULATE` multiplies colour and alpha by the second texture's. `GL_ADD` adds the second texture's colour,
/// clamped to 1, and multiplies the alphas.
///
/// - colour: The interpolated colour and alpha.
/// - coordinates0: The first texture's coordinates.
/// - coordinates1: The second texture's coordinates.
/// - texture0: The stage's texture.
/// - texture1: The second texture; any texture when there is none.
/// - sampler0: The first texture's sampler.
/// - sampler1: The second texture's sampler.
/// - window0: Where the first texture lies in `texture0`.
/// - window1: Where the second texture lies in `texture1`.
/// - multitexture: 0 for no second texture, 1 for `GL_MODULATE`, 2 for `GL_ADD`.
/// - alphaTest: 0 for none, 1 for `GT0`, 2 for `LT128`, 3 for `GE128` (`GLS_ATEST_*`, `tr_local.h`).
/// - Returns: The colour that the pipeline blends with what is drawn.
static inline float4 shadedColour(
    float4 colour, float2 coordinates0, float2 coordinates1, metal::texture2d<float> texture0,
    metal::texture2d<float> texture1, metal::sampler sampler0, metal::sampler sampler1,
    constant TextureWindow &window0, constant TextureWindow &window1, uint multitexture, uint alphaTest) {
    colour *= texture0.sample(sampler0, windowed(coordinates0, window0));
    if (multitexture == 1) {
        colour *= texture1.sample(sampler1, windowed(coordinates1, window1));
    } else if (multitexture == 2) {
        float4 second = texture1.sample(sampler1, windowed(coordinates1, window1));
        colour = float4(metal::min(colour.rgb + second.rgb, 1.0), colour.a * second.a);
    }
    // GL_State (tr_backend.c): glAlphaFunc GL_GREATER 0, GL_LESS 0.5 and GL_GEQUAL 0.5.
    if ((alphaTest == 1 && colour.a <= 0.0) || (alphaTest == 2 && colour.a >= 0.5)
        || (alphaTest == 3 && colour.a < 0.5)) {
        metal::discard_fragment();
    }
    return colour;
}

#endif
