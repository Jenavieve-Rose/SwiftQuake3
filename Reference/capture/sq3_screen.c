/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what a screen capture needs to be drawn again by the port (T9.6, T10.5). Only the client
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

/*
sq3_view <x> <y> <z> <pitch> <yaw> <fov_x> <fov_y> <time> <name>: draws one extra frame holding the loaded world
alone, seen from a point with every area open, and saves it as screenshots/<name>.tga (T10.5). The client's own
frame (the game's scene and its 2D) is not in it: the screenshot reads the frame back before it is shown.
*/
static void SQ3_View_f( void ) {
	refdef_t	refdef;
	vec3_t		angles;

	if ( Cmd_Argc() != 10 ) {
		Com_Printf( "usage: sq3_view <x> <y> <z> <pitch> <yaw> <fov_x> <fov_y> <time> <name>\n" );
		return;
	}
	Com_Memset( &refdef, 0, sizeof( refdef ) );
	refdef.width = cls.glconfig.vidWidth;
	refdef.height = cls.glconfig.vidHeight;
	refdef.vieworg[0] = atof( Cmd_Argv( 1 ) );
	refdef.vieworg[1] = atof( Cmd_Argv( 2 ) );
	refdef.vieworg[2] = atof( Cmd_Argv( 3 ) );
	angles[PITCH] = atof( Cmd_Argv( 4 ) );
	angles[YAW] = atof( Cmd_Argv( 5 ) );
	angles[ROLL] = 0;
	AnglesToAxis( angles, refdef.viewaxis );
	refdef.fov_x = atof( Cmd_Argv( 6 ) );
	refdef.fov_y = atof( Cmd_Argv( 7 ) );
	refdef.time = atoi( Cmd_Argv( 8 ) );
	re.BeginFrame( STEREO_CENTER );
	re.ClearScene();
	re.RenderScene( &refdef );
	Cmd_ExecuteString( va( "screenshot %s", Cmd_Argv( 9 ) ) );
	re.EndFrame( NULL, NULL );
}

void SQ3_RegisterScreenCommand( void ) {
	Cmd_AddCommand( "sq3_realtime", SQ3_Realtime_f );
	Cmd_AddCommand( "sq3_view", SQ3_View_f );
}

#endif
