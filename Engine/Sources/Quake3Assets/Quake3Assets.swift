// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3Assets
//
// Decoders for the game's file formats: BSP46 maps, MD3 models, TGA and JPEG images, material scripts, WAV sounds, fonts and RoQ video. Every decoded value is immutable and Sendable.
//
// Ported from: qcommon/qfiles.h, renderer/tr_image.c, tr_shader.c, tr_model.c, client/snd_mem.c, client/cl_cin.c
// First code lands in design-doc Phase 3. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
