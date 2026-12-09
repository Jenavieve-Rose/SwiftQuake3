// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3MetalRenderer
//
// The Metal 4 renderer: scene front end, material compiler, world, models, sky, fog, portals and the 2D layer. The only module that imports Metal.
//
// Ported from: renderer/tr_*.c (front end ported; OpenGL back end rewritten)
// First code lands in design-doc Phase 9. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
