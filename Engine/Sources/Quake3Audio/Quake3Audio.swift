// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3Audio
//
// Quake III's sound rules (which sound plays, on which channel, how loud at what distance) and the PHASE output that carries them out. The only module that imports PHASE.
//
// Ported from: client/snd_dma.c (policy only; PHASE replaces the mixer)
// First code lands in design-doc Phase 12. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
