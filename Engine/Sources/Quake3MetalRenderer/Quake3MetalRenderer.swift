// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3MetalRenderer
//
// The Metal 4 renderer: scene front end, material compiler, world, models, sky, fog, portals and the 2D layer. The only module that imports Metal.
//
// Ported from: renderer/tr_*.c (front end ported; OpenGL back end rewritten)
// Device/ holds the device, frames in flight and surfaces (chunk 9.1); Shaders/ holds every shader, compiled
// by the build into the module's default library.
// Calibration/ is the one place for axes, depth, winding and texture origin (chunk 9.2). Textures/ makes
// textures as tr_image.c did and copies them to the GPU (chunk 9.3).
// Materials/ finishes shaders as tr_shader.c did and compiles their pipelines when they are registered
// (chunk 9.4).
// Stages/ works out each vertex's colour and texture coordinates for a stage, as tr_shade_calc.c did: on the
// GPU (Shaders/Stage.metal) with a Swift reference (chunk 9.5).
