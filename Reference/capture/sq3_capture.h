/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: hooks compiled into the ioquake3 reference build only.
Nothing in this file is part of the Swift port.
*/
#ifndef SQ3_CAPTURE_H
#define SQ3_CAPTURE_H

/* Seeds rand() from SQ3_SEED and returns 1; returns 0 when the variable is unset. */
int SQ3_SeedRandom( void );

/* 1 when SQ3_SEED is set, so the engine must not ask the system for random bytes. */
int SQ3_SeedIsInjected( void );

/* When SQ3_CLOCK_STEP_MSEC is set, stores the injected time and returns 1. Every read advances
   the clock by that many milliseconds, so a run takes the same path however fast the Mac is. */
int SQ3_Milliseconds( int *milliseconds );

/* Registers the sq3_* capture commands. */
void SQ3_RegisterCaptureCommands( void );

/* Registers sq3_network, which only the client has. */
void SQ3_RegisterNetworkCommand( void );

/* Registers sq3_realtime, which only the client has. */
void SQ3_RegisterScreenCommand( void );

#endif
