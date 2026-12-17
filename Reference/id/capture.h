/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: shared declarations of the id capture program, which links id's
own 1.32b C files. Nothing in this folder is part of the Swift port.
*/
#ifndef SQ3_ID_CAPTURE_H
#define SQ3_ID_CAPTURE_H

#include "client/client.h"
#include <setjmp.h>

#define MAX_FIELDS 32

extern FILE *trace;

/* Writes text with a backslash as \\ and every byte outside printable ASCII as \xNN. */
void WriteEscaped( const char *text );

/* Writes one trace row: the label, a tab, the escaped text. Console output so far goes first. */
void WriteRow( const char *label, const char *text );

/* Writes the console output collected since the last row as one "print" row. */
void FlushPrints( void );

/* One verb of a capture script. Returns 0 when the group does not know the verb. */
int RunConsoleStep( int count, char **field );
int RunKeyStep( int count, char **field );
int RunTextStep( int count, char **field );
int RunHostStep( int count, char **field );
int RunFileStep( int count, char **field );
int RunAssetStep( int count, char **field );
int RunCollisionStep( int count, char **field );
int RunVirtualMachineStep( int count, char **field );
int RunNetworkStep( int count, char **field );
int RunWorldStep( int count, char **field );
int RunServerStep( int count, char **field );
int RunMovementStep( int count, char **field );
int RunLibraryStep( int count, char **field );
int RunGameClientStep( int count, char **field );
int RunBotStep( int count, char **field );

/* Registers every cvar Com_Frame reads, with Com_Init's defaults. */
void RegisterHostVariables( void );

/* Writes the math trace: each function over inputs drawn from id's own Q_rand. */
void WriteMathTrace( void );

/* While set, console output is thrown away. */
extern int muted;

#endif
