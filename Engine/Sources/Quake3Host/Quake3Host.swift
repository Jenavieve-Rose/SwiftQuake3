// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3Host
//
// The host: the system-event queue, the clock, the frame order that ties server and client together, and recovery from drop errors.
//
// Ported from: qcommon/common.c
// First code lands in design-doc Phase 13. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
