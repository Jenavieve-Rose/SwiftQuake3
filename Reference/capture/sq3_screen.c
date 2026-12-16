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

/* The entities sq3_entity queued for the next sq3_view. */
#define SQ3_MAX_ENTITIES 16
static refEntity_t sq3Entities[SQ3_MAX_ENTITIES];
static int sq3EntityCount;

/*
sq3_entity <type> <origin> <old origin> <forward> <left> <up> <frame> <old frame> <skin> <shader|-> <rgba>
<radius> <rotation> <shader time>: queues an entity for the next sq3_view (T11.5): portal surfaces, which the game would have sent, and
rails, which the client game would have added, and models. Vectors are three numbers; the shader is registered by
name, or for a model (type 0) the model.
*/
static void SQ3_Entity_f( void ) {
	refEntity_t *ent;
	int i;

	if ( Cmd_Argc() != 28 || sq3EntityCount == SQ3_MAX_ENTITIES ) {
		Com_Printf( "usage: sq3_entity <type> <origin> <old origin> <forward> <left> <up> <frame> <old frame> "
			"<skin> <shader|-> <rgba> <radius> <rotation> <shader time>\n" );
		return;
	}
	ent = &sq3Entities[sq3EntityCount++];
	Com_Memset( ent, 0, sizeof( *ent ) );
	ent->reType = atoi( Cmd_Argv( 1 ) );
	for ( i = 0; i < 3; i++ ) {
		ent->origin[i] = atof( Cmd_Argv( 2 + i ) );
		ent->oldorigin[i] = atof( Cmd_Argv( 5 + i ) );
		ent->axis[0][i] = atof( Cmd_Argv( 8 + i ) );
		ent->axis[1][i] = atof( Cmd_Argv( 11 + i ) );
		ent->axis[2][i] = atof( Cmd_Argv( 14 + i ) );
	}
	ent->frame = atoi( Cmd_Argv( 17 ) );
	ent->oldframe = atoi( Cmd_Argv( 18 ) );
	ent->skinNum = atoi( Cmd_Argv( 19 ) );
	if ( strcmp( Cmd_Argv( 20 ), "-" ) && ent->reType == RT_MODEL ) {
		ent->hModel = re.RegisterModel( Cmd_Argv( 20 ) );
	} else if ( strcmp( Cmd_Argv( 20 ), "-" ) ) {
		ent->customShader = re.RegisterShader( Cmd_Argv( 20 ) );
	}
	for ( i = 0; i < 4; i++ ) {
		ent->shaderRGBA[i] = atoi( Cmd_Argv( 21 + i ) );
	}
	ent->radius = atof( Cmd_Argv( 25 ) );
	ent->rotation = atof( Cmd_Argv( 26 ) );
	ent->shaderTime = atof( Cmd_Argv( 27 ) );
}

/*
sq3_view <x> <y> <z> <pitch> <yaw> <fov_x> <fov_y> <time> <name>: draws one extra frame holding the loaded world
and the entities sq3_entity queued, seen from a point with every area open, and saves it as
screenshots/<name>.tga (T10.5, T11.5). The client's own frame (the game's scene and its 2D) is not in it: the
screenshot reads the frame back before it is shown. The queue is emptied.
*/
static void SQ3_View_f( void ) {
	refdef_t	refdef;
	vec3_t		angles;
	int			i;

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
	for ( i = 0; i < sq3EntityCount; i++ ) {
		re.AddRefEntityToScene( &sq3Entities[i] );
	}
	sq3EntityCount = 0;
	re.RenderScene( &refdef );
	Cmd_ExecuteString( va( "screenshot %s", Cmd_Argv( 9 ) ) );
	re.EndFrame( NULL, NULL );
}

void SQ3_RegisterScreenCommand( void ) {
	Cmd_AddCommand( "sq3_realtime", SQ3_Realtime_f );
	Cmd_AddCommand( "sq3_view", SQ3_View_f );
	Cmd_AddCommand( "sq3_entity", SQ3_Entity_f );
}

#endif
