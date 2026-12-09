// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3Client
//
// The client: connection, snapshot parsing, input, the bridges to the cgame and UI bytecode, console, demos and cinematics. Declares the SceneRenderer and SoundSystem protocols the backends conform to.
//
// Ported from: client/cl_*.c
// First code lands in design-doc Phase 8. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
