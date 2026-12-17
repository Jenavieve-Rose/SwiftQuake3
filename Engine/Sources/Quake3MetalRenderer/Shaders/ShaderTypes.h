// SPDX-License-Identifier: GPL-2.0-or-later
//
// ShaderTypes.h
//
// The structures more than one shader file uses. Each has a Swift mirror with the same layout; the
// `shaderLayouts` kernel (Layouts.metal) reports every size, alignment and offset, and a test compares them
// with Swift's `MemoryLayout` (T9.5). Change both sides together.

#ifndef SHADER_TYPES_H
#define SHADER_TYPES_H

#include <metal_stdlib>

/// The most texture modifiers a bundle holds (`TR_MAX_TEXMODS`, `tr_local.h`).
#define STAGE_MAX_MODIFIERS 4

/// One vertex of a stage, with its colour and texture coordinates worked out (`tess.svars`, `tr_local.h`).
///
/// 48 bytes: the position at 0, the first texture's coordinates at 16, the second's at 24 and the colour at 32.
/// `MaterialVertex` in Swift has the same layout.
struct MaterialVertex {
    /// The position in world units, with w set to 1.
    metal::float4 position;

    /// The first texture's coordinates: s across, t down.
    metal::float2 texture0;

    /// The second texture's coordinates, used only with a second texture.
    metal::float2 texture1;

    /// The colour and alpha, each 0 to 1.
    metal::float4 colour;
};

/// What every vertex of a draw shares.
///
/// 64 bytes, 16-byte aligned. `MaterialUniforms` in Swift has the same layout.
struct MaterialUniforms {
    /// The matrix from world space to clip space.
    metal::float4x4 clipFromWorld;

    /// The plane a portal view cuts along, in the draw's own space: a vertex is kept where dot(xyz, position)
    /// + w is not negative. (0, 0, 0, 1) keeps everything.
    metal::float4 clipPlane;
};

/// Where a texture lies in the texture it is drawn from, and the coordinates it keeps to there.
///
/// 32 bytes, 16-byte aligned. A lightmap packed into an atlas page clamps its coordinates to its own texel
/// centres, which is what clamping to its edge did when it was a texture of its own, then scales and moves them
/// into its cell. Every other texture has the identity: no clamp, scale 1, offset 0. `TextureWindow` in Swift has
/// the same layout.
struct TextureWindow {
    /// The scale (x, y) and the offset (z, w) taking the texture's coordinates into the page's.
    metal::float4 transform;

    /// The lowest (x, y) and highest (z, w) coordinates, in the texture's own space.
    metal::float4 bounds;
};

/// One vertex of a surface before any stage (`tess.xyz`, `tess.normal`, `tess.texCoords`, `tess.vertexColors`).
///
/// 64 bytes: the position at 0, the normal at 16, the surface's coordinates at 32, the lightmap's at 40 and the
/// colour at 48. `SurfaceVertex` in Swift has the same layout.
struct SurfaceVertex {
    /// The position in world units, with w set to 1.
    metal::float4 position;

    /// The normal, of unit length, with w 0.
    metal::float4 normal;

    /// The surface's texture coordinates.
    metal::float2 texture;

    /// The lightmap's texture coordinates.
    metal::float2 lightmap;

    /// The vertex's colour: red, green, blue and alpha bytes.
    metal::uchar4 colour;
};

/// One texture modifier of a bundle (`texModInfo_t`, `tr_local.h`), packed for the stage kernel.
///
/// 32 bytes. What `values` holds depends on `kind`:
/// - 1, turbulence: the wave's base, amplitude, phase and frequency (only the last three are used).
/// - 2, scale: the scales of s and t in x and y.
/// - 3, scroll: the speeds of s and t in x and y, in images a second.
/// - 4, stretch: the wave's base, amplitude, phase and frequency, with `function` its table.
/// - 5, transform: the matrix's m00, m01, m10 and m11, with `translation` added.
/// - 6, rotate: the speed in degrees a second in x.
/// - 7, entity translate: nothing; the speed is the program's `entityScroll`.
/// `StageModifier` in Swift has the same layout.
struct StageModifier {
    /// The modifier's numbers, by kind.
    metal::float4 values;

    /// What `transform` adds to s and t.
    metal::float2 translation;

    /// What the modifier does, 1 to 7 as listed above.
    uint kind;

    /// The wave table a stretch reads: 0 sine, 1 square, 2 triangle, 3 sawtooth, 4 inverse sawtooth.
    uint function;
};

/// Where one texture's coordinates come from and how they move (`textureBundle_t`, `tr_local.h`).
///
/// 176 bytes: the two vectors at 0 and 16, the source at 32, the modifier count at 36 and the modifiers at 48.
/// `StageBundle` in Swift has the same layout.
struct StageBundle {
    /// The vector s is measured along, for `tcGen vector`; w unused.
    metal::float4 vectorS;

    /// The vector t is measured along.
    metal::float4 vectorT;

    /// Where the coordinates come from: 0 nowhere (the bundle and those after it are skipped), 1 the surface,
    /// 2 the lightmap, 3 the two vectors, 4 an environment map.
    uint coordinates;

    /// The number of modifiers applied, in order.
    uint modifierCount;

    /// The modifiers.
    StageModifier modifiers[STAGE_MAX_MODIFIERS];
};

/// Everything the stage kernel needs for one stage of one draw: the stage's generators and the scene.
///
/// 576 bytes. Colour kinds: 0 identity, 1 identity lighting, 2 diffuse lighting, 3 exact vertex, 4 constant,
/// 5 vertex, 6 one minus vertex, 7 wave, 8 noise, 9 entity, 10 one minus entity. Alpha kinds: 0 keep the colour's
/// alpha, 1 opaque, 2 constant, 3 wave, 4 specular, 5 entity, 6 one minus entity, 7 vertex, 8 one minus vertex,
/// 9 portal. Fog kinds: 0 none, 1 fade the colour, 2 fade colour and alpha, 3 fade the alpha, 4 the fog pass
/// (the fog's colour, and fog coordinates in the first texture). `StageProgram` in Swift has the same layout and
/// makes the numbers from a compiled stage.
struct StageProgram {
    /// The colour wave's base, amplitude, phase and frequency.
    metal::float4 colourWave;

    /// The alpha wave's base, amplitude, phase and frequency.
    metal::float4 alphaWave;

    /// The viewer in the entity's space; w unused.
    metal::float4 viewOrigin;

    /// The viewer in the world, for portals.
    metal::float4 worldViewOrigin;

    /// The entity's light from every side, 0 to 255 each.
    metal::float4 ambientLight;

    /// The entity's light from `lightDirection`.
    metal::float4 directedLight;

    /// Where that light comes from, of unit length.
    metal::float4 lightDirection;

    /// How far `tcMod entityTranslate` moves the image, in images a second.
    metal::float2 entityScroll;

    /// The material's time in seconds.
    float time;

    /// The light scale, 1 / 2^overbright bits.
    float identityLight;

    /// The distance at which a portal is opaque.
    float portalRange;

    /// The colour generator, as listed above.
    uint colourKind;

    /// The colour wave's table.
    uint colourFunction;

    /// The alpha generator, as listed above.
    uint alphaKind;

    /// The alpha wave's table.
    uint alphaFunction;

    /// The constant colour and constant alpha.
    metal::uchar4 constantColour;

    /// The entity's colour.
    metal::uchar4 entityColour;

    /// The number of vertices; threads past it do nothing.
    uint vertexCount;

    /// The two textures' coordinates.
    StageBundle bundles[2];

    /// The fog's distance vector: a point's dot product with xyz, plus w, is its fog s.
    metal::float4 fogDistance;

    /// The fog's depth vector: a point's dot product with xyz, plus w, is its depth under the fog's surface.
    metal::float4 fogDepth;

    /// The fog's colour.
    metal::uchar4 fogColour;

    /// The viewer's depth under the fog's surface; negative when the viewer is outside the fog.
    float fogEyeDepth;

    /// What fog does to the stage, as listed above.
    uint fogKind;

    /// 1 when the stage's fragments work out the fog at each pixel (`r_fog` 1 and 2), so the kernel leaves the
    /// colour unfaded and the fog pass's coordinates unset; 0 for id's fog at each vertex.
    uint fogPerPixel;
};

/// The most vertex deforms a material holds (`MAX_SHADER_DEFORMS`, `tr_local.h`).
#define DEFORM_MAX_STEPS 3

/// One deform that moves each vertex on its own, with its batch-wide values worked out on the CPU
/// (`VertexDeform` in Swift).
///
/// 48 bytes. `kind` is 0 nothing, 1 push, 2 wave, 3 normals, 4 bulge, 5 move or 6 planar shadow; what `values`
/// and `more` hold depends on it:
/// - 1, push: the distance along the normal in `values.x`.
/// - 2, wave: the wave's base, amplitude, phase and frequency in `values`, the spread in `more.x` and the
///   material's time in `more.y`, with `table` its wave table.
/// - 3, normals: the amplitude in `values.x` and the noise's time in `values.y`.
/// - 4, bulge: the width, height and travel so far in `values.xyz`.
/// - 5, move: the offset in `values.xyz`.
/// - 6, planar shadow: the ground's direction in `values.xyz`, its distance in `values.w`, the scaled light in
///   `more.xyz`.
/// `DeformStep` in Swift has the same layout.
struct DeformStep {
    /// The deform's first four numbers, by kind.
    metal::float4 values;

    /// The deform's other numbers, by kind.
    metal::float4 more;

    /// The kind, 0 to 6.
    uint kind;

    /// A wave's table: 0 sine to 4 inverse sawtooth.
    uint table;

    /// Unused, to keep the size a multiple of 16.
    metal::uint2 padding;
};

/// A batch's vertex deforms, in id's order, for the `deformVertices` kernel (Deform.metal).
///
/// 160 bytes: three steps, then the number of steps and of vertices. `DeformProgram` in Swift has the same
/// layout.
struct DeformProgram {
    /// The deforms; those from `stepCount` on are unused.
    DeformStep steps[DEFORM_MAX_STEPS];

    /// The number of deforms, 1 to 3.
    uint stepCount;

    /// The number of vertices; threads past it do nothing.
    uint vertexCount;

    /// Unused, to keep the size a multiple of 16.
    metal::uint2 padding;
};

/// What the final pass reads besides the frame (`Screen.metal`): the display's ramp, which replaces 1.32b's hardware
/// gamma ramp (`GLimp_SetGamma`).
struct ScreenUniforms {
    /// The shown level of each of the frame's 256 levels, 0 to 1: `r_gamma`'s curve, scaled by the overbright
    /// bits and held at 1 (`ColorMappings.gammaTable`), or the identity when the display ramp is off.
    float ramp[256];
};

/// What the froxel volume's kernels read each frame (`FogVolume.metal`, doc D-21): the view the grid follows, the
/// last frame's view for reprojection, the sun and its shadow maps, the light grid and the lighting weights.
///
/// 400 bytes, every member 16-byte aligned. `FroxelUniforms` in Swift has the same layout.
struct FroxelUniforms {
    /// The sun's static shadow map's matrix from world space to its clip space, a parallel projection.
    metal::float4x4 sunWorld;

    /// The matrix of the sun's map of moving things around the viewer.
    metal::float4x4 sunMoving;

    /// The viewer's origin in xyz; w is the depth where the grid's first slice ends.
    metal::float4 origin;

    /// The view's forward axis in xyz; w is the depth where the grid's last slice ends.
    metal::float4 forward;

    /// The view's left axis in xyz; w is the tangent of half the horizontal field of view.
    metal::float4 left;

    /// The view's up axis in xyz; w is the tangent of half the vertical field of view.
    metal::float4 up;

    /// The last frame's origin in xyz; w is how much of the last frame's light is kept, 0 for none.
    metal::float4 previousOrigin;

    /// The last frame's forward axis in xyz; w unused.
    metal::float4 previousForward;

    /// The last frame's left axis in xyz; w is its horizontal tangent.
    metal::float4 previousLeft;

    /// The last frame's up axis in xyz; w is its vertical tangent.
    metal::float4 previousUp;

    /// The direction towards the sun in xyz; w is 1 with a sun, 0 without.
    metal::float4 sunDirection;

    /// The sun's light in rgb, 1 for full strength; w is 1 when the map of moving things is drawn this frame.
    metal::float4 sunLight;

    /// Shadow biases: x for the sun's static map and y for its moving map, in depth units; z for lights, in world
    /// units; w is the light maps' near distance (`LightProjection.near`).
    metal::float4 shadowBias;

    /// How strongly each light shows in fog: x the light grid, y dynamic lights, z the sun; w is the phase
    /// function's anisotropy, from -1 (back) to 1 (forward).
    metal::float4 weights;

    /// The light grid's first point in xyz; w is 1 when the world has a light grid.
    metal::float4 gridOrigin;

    /// The reciprocal of the light grid's cell size in xyz; w unused.
    metal::float4 gridInverseCell;

    /// The light grid's number of points along x, y and z; w unused.
    metal::uint4 gridSize;

    /// x the number of fogs, y the number of lights; z and w unused.
    metal::uint4 counts;

    /// x is where in its slice each froxel's light is sampled this frame, 0 to 1; y, z and w unused.
    metal::float4 jitter;
};

/// A fog the froxel volume fills its slices from: a map's fog box or the haze. 48 bytes; `FroxelFog` in Swift.
struct FroxelFog {
    /// The box's lowest corner in xyz; w is the reciprocal of the distance to opaque.
    metal::float4 minimum;

    /// The box's highest corner in xyz; w is 1 when the fog shows its own colour without light, 0 otherwise.
    metal::float4 maximum;

    /// The fog's colour in rgb, 0 to 1; w is 1 for a box, 0 for fog everywhere (the haze).
    metal::float4 colour;
};

/// A dynamic light that the froxel volume adds to fog. 32 bytes; `FroxelLight` in Swift.
struct FroxelLight {
    /// The light's centre in xyz; w is its radius.
    metal::float4 origin;

    /// The light's colour in rgb, 0 to 1; w is its slot in the light shadow maps, or -1 without a map.
    metal::float4 colour;
};

/// One model shadow of a frame under `cg_shadows 4` (doc D-22): its map's projection and how it fades. 80 bytes,
/// 16-byte aligned; `ModelShadowData` in Swift.
struct ModelShadowData {
    /// The matrix from world space to the map's clip space: x and y from -1 to 1 across the map, z from 0 nearest
    /// the light to 1 past the shadow's reach.
    metal::float4x4 mapFromWorld;

    /// x: the world units the map's depth spans; y: the distance past the model at which its shadow has faded
    /// away; z: the distance at which it starts to fade; w: the number of the frame's shadows, the same in every
    /// entry.
    metal::float4 parameters;
};

#endif
