/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what a screen capture needs to be drawn again by the port (T9.6). Only the client
has a screen, so only its build has the command. Nothing in this file is part of the Swift port.
*/
#ifndef DEDICATED

#include "../client/client.h"
#include "sq3_capture.h"

#include <stdio.h>

/*
sq3_realtime <file>: writes cls.realtime, the time the user interface was last drawn at (UI_REFRESH), as a decimal
line. Run just before `screenshot`, which reads back the frame drawn at that time.
*/
static void SQ3_Realtime_f( void ) {
	FILE *file;

	if ( Cmd_Argc() != 2 ) {
		Com_Printf( "usage: sq3_realtime <file>\n" );
		return;
	}
	file = fopen( Cmd_Argv( 1 ), "wb" );
	if ( !file ) {
		Com_Error( ERR_FATAL, "sq3_realtime: can't write %s", Cmd_Argv( 1 ) );
	}
	fprintf( file, "%d\n", cls.realtime );
	fclose( file );
}

void SQ3_RegisterScreenCommand( void ) {
	Cmd_AddCommand( "sq3_realtime", SQ3_Realtime_f );
}

#endif
