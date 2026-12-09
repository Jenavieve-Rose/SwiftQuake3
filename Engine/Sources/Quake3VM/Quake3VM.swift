// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3VM
//
// The QVM bytecode loader, the sandboxed interpreter and the system-call bridge that the game, cgame and UI modules run on.
//
// Ported from: qcommon/vm.c, qcommon/vm_interpreted.c
// First code lands in design-doc Phase 5. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
