/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what the asset captures share. Only the third capture program links them.
*/
#ifndef SQ3_ID_ASSETS_H
#define SQ3_ID_ASSETS_H

#include "capture.h"
#include "renderer/tr_local.h"

/* A row of formatted text. */
void QDECL WriteFormatted( const char *label, const char *format, ... );

/* The bits of a float, so that a trace compares it exactly. */
unsigned Bits( float value );

int RunMaterialStep( int count, char **field );
int RunImageStep( int count, char **field );
int RunModelStep( int count, char **field );
int RunSoundStep( int count, char **field );

/* Sets up the functions id's renderer calls the engine through, once. */
void PrepareRenderer( void );

/* R_LoadImage, and the pixels are thrown away. */
qboolean ImageLoads( const char *name );

/* The name of the film a script started last. */
extern char filmName[MAX_QPATH];
#endif
