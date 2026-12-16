/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: sq3_openal, the OpenAL reference of design doc 12.9 (T12.9).

`sq3_openal <file>` writes every sound call the client makes (snd_main.c) and, after each update, the listener and
every active source as ioquake3 handed them to OpenAL, read back from OpenAL (snd_openal.c). `sq3_openal` alone
closes the file. Rows are tab-separated, vectors as three fields; a `clock` row gives Sys_Milliseconds whenever it
changed since the last row. Nothing in this file is part of the Swift port.
*/
#include "q_shared.h"
#include "qcommon.h"
#include "sq3_capture.h"

#include <stdarg.h>

static FILE *sq3_audioTrace;
static int sq3_audioClock = -1;

FILE *SQ3_AudioTrace( void ) {
	return sq3_audioTrace;
}

void SQ3_AudioCall( const char *format, ... ) {
	va_list arguments;
	int now;

	if ( !sq3_audioTrace ) {
		return;
	}
	now = Sys_Milliseconds();
	if ( now != sq3_audioClock ) {
		sq3_audioClock = now;
		fprintf( sq3_audioTrace, "clock\t%d\n", now );
	}
	va_start( arguments, format );
	vfprintf( sq3_audioTrace, format, arguments );
	va_end( arguments );
	fputc( '\n', sq3_audioTrace );
}

const char *SQ3_AudioVector( const float *vector ) {
	static char buffers[4][64];
	static int next;
	char *buffer = buffers[next++ & 3];

	if ( !vector ) {
		return "-\t-\t-";
	}
	Com_sprintf( buffer, sizeof( buffers[0] ), "%.9g\t%.9g\t%.9g", vector[0], vector[1], vector[2] );
	return buffer;
}

static void SQ3_OpenAL_f( void ) {
	if ( sq3_audioTrace ) {
		fclose( sq3_audioTrace );
		sq3_audioTrace = NULL;
	}
	if ( Cmd_Argc() < 2 ) {
		return;
	}
	sq3_audioTrace = fopen( Cmd_Argv( 1 ), "w" );
	sq3_audioClock = -1;
	if ( !sq3_audioTrace ) {
		Com_Error( ERR_FATAL, "sq3_openal: cannot write %s", Cmd_Argv( 1 ) );
	}
}

void SQ3_RegisterOpenALCommand( void ) {
	Cmd_AddCommand( "sq3_openal", SQ3_OpenAL_f );
}
