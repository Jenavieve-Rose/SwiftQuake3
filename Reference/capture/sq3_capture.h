/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: hooks compiled into the ioquake3 reference build only.
Nothing in this file is part of the Swift port.
*/
#ifndef SQ3_CAPTURE_H
#define SQ3_CAPTURE_H

#include <stdio.h>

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

/* Registers sq3_openal, the OpenAL reference (sq3_openal.c). */
void SQ3_RegisterOpenALCommand( void );

/* The open sq3_openal file, or NULL. */
FILE *SQ3_AudioTrace( void );

/* Writes one row to the sq3_openal file, after a clock row when the time changed; does nothing without one. */
void SQ3_AudioCall( const char *format, ... );

/* A vector as three tab-separated fields, or "-" three times for NULL; four calls may share a row. */
const char *SQ3_AudioVector( const float *vector );

#endif
