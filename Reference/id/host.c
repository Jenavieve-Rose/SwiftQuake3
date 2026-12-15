/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's frame clock, startup line and
config file (common.c).
*/
#include "capture.h"

extern cvar_t *com_viewlog, *com_speeds, *com_dedicated, *com_timescale, *com_fixedtime, *com_journal, *com_maxfps;
extern cvar_t *com_timedemo, *com_sv_running, *com_cl_running, *com_showtrace, *com_cameraMode, *com_dropsim;
extern int com_frameMsec;
extern void Com_ParseCommandLine( char *commandLine );
extern qboolean Com_SafeMode( void );
extern qboolean Com_AddStartupCommands( void );
extern void Com_WriteConfigToFile( const char *filename );

int c_traces, c_brush_traces, c_patch_traces, c_pointcontents;

static char **clockField;
static int clockReads, clockCount;
static int serverMsec;

#if !defined( SQ3_SERVER ) && !defined( SQ3_CLIENT )
/* Each read of the system's events finds none, at the next time the script lists. */
sysEvent_t Sys_GetEvent( void ) {
	sysEvent_t event;

	memset( &event, 0, sizeof( event ) );
	if ( clockReads + 1 >= clockCount ) {
		fprintf( stderr, "idcapture: the frame needs more clock reads than its step lists\n" );
		exit( 1 );
	}
	event.evTime = atoi( clockField[++clockReads] );
	return event;
}
#endif

int Sys_Milliseconds( void ) { return 0; }
#if !defined( SQ3_NETWORK ) && !defined( SQ3_SERVER ) && !defined( SQ3_CLIENT )
/* The sixth and eighth programs, and the client one, have id's own. */
qboolean NET_GetLoopPacket( netsrc_t socket, netadr_t *from, msg_t *message ) { return qfalse; }
void MSG_Init( msg_t *buffer, byte *data, int length ) {}
void SV_Frame( int msec ) { serverMsec = msec; }
void CL_Frame( int msec ) {}
#endif

void RegisterHostVariables( void ) {
	com_dedicated = Cvar_Get( "dedicated", "0", CVAR_LATCH );
	com_maxfps = Cvar_Get( "com_maxfps", "85", CVAR_ARCHIVE );
	com_timescale = Cvar_Get( "timescale", "1", CVAR_CHEAT | CVAR_SYSTEMINFO );
	com_fixedtime = Cvar_Get( "fixedtime", "0", CVAR_CHEAT );
	com_showtrace = Cvar_Get( "com_showtrace", "0", CVAR_CHEAT );
	com_viewlog = Cvar_Get( "viewlog", "0", CVAR_CHEAT );
	com_speeds = Cvar_Get( "com_speeds", "0", 0 );
	com_timedemo = Cvar_Get( "timedemo", "0", CVAR_CHEAT );
	com_cameraMode = Cvar_Get( "com_cameraMode", "0", CVAR_CHEAT );
	com_sv_running = Cvar_Get( "sv_running", "0", CVAR_ROM );
	com_cl_running = Cvar_Get( "cl_running", "0", CVAR_ROM );
	com_journal = Cvar_Get( "journal", "0", CVAR_INIT );
	com_dropsim = Cvar_Get( "com_dropsim", "0", CVAR_CHEAT );
	com_dedicated->modified = com_viewlog->modified = qfalse;
}

/* frame <time> <time> …: one Com_Frame, whose event loop sees these times in order. */
static void RunFrame( int count, char **field ) {
	char text[128];

	clockField = field;
	clockCount = count;
	clockReads = 0;
	com_dedicated->modified = qfalse;
	/* The last time is for the client's second event loop, which does not pace the frame. */
	Com_Frame();
	sprintf( text, "%d %d %d %d", clockReads - ( com_dedicated->integer ? 0 : 1 ), com_frameMsec, serverMsec,
		com_frameTime );
	WriteRow( "frame", text );
}

int RunHostStep( int count, char **field ) {
	static char commandLine[4096];

	if ( !strcmp( field[0], "hostvars" ) ) {
		RegisterHostVariables();
	} else if ( !strcmp( field[0], "frame" ) ) {
		RunFrame( count, field );
	} else if ( !strcmp( field[0], "startup" ) ) {
		Q_strncpyz( commandLine, field[1], sizeof( commandLine ) );
		Com_ParseCommandLine( commandLine );
	} else if ( !strcmp( field[0], "startupvar" ) ) {
		Com_StartupVariable( count > 1 ? field[1] : NULL );
	} else if ( !strcmp( field[0], "safemode" ) ) {
		WriteRow( "safemode", Com_SafeMode() ? "yes" : "no" );
	} else if ( !strcmp( field[0], "startupcommands" ) ) {
		WriteRow( "added", Com_AddStartupCommands() ? "yes" : "no" );
	} else if ( !strcmp( field[0], "config" ) ) {
		Com_WriteConfigToFile( "q3config.cfg" );
	} else {
		return 0;
	}
	return 1;
}
