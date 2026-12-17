/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's server running a game module (sv_init.c, sv_game.c,
sv_world.c and the rest of the server). The module is the retail bytecode, run by id's interpreter. The client is not
linked (Phase 8). Nor is the bot library in idcapture-server, so what the server asks of it does nothing there, and its
scripts turn bots off; idcapture-server-bots builds this file with SQ3_SERVER_BOTS and links sv_bot.c and the whole
library instead (server_bots.c).
*/
#include "capture.h"
#include "server/server.h"
#include "qcommon/vm_local.h"
#include "game/botlib.h"

/* The files under test allocate here (idcapture.py): id's own hunk keeps addresses in an int. */
void *Sq3_HunkAlloc( int size, ha_pref preference ) {
	return calloc( 1, size );
}

/* A float to an int as x86 does it: what doesn't fit becomes the lowest number. */
int Sq3_Truncate( float value ) {
	return value >= -2147483648.0f && value < 2147483648.0f ? (int)value : (int)0x80000000;
}

/* What the server asks of the client, which is not linked. */
void CL_MapLoading( void ) {}
void CL_ShutdownAll( void ) {}
void CL_ShutdownCGame( void ) {}
void CL_ShutdownUI( void ) {}
void CIN_CloseAllVideos( void ) {}
void S_StopAllSounds( void ) {}

#ifndef SQ3_SERVER_BOTS
/* What the server asks of the bot library (sv_bot.c), which is not linked. */
void SV_BotInitCvars( void ) {}
void SV_BotInitBotLib( void ) {}
void SV_BotFrame( int time ) {}
int bot_enable;

/* id's server always loads the bot library. A game with bots off still asks it one question (BotTestAAS, when its
   unregistered variables read sv_cheats), and with no map loaded for bots the answer is no. */
static int NoNavigation( void ) { return 0; }
static botlib_export_t noBots = { .aas = { .AAS_Initialized = NoNavigation } };
botlib_export_t *botlib_export = &noBots;
#endif

/* The clock stands still at zero, as Sys_Milliseconds does (host.c). */
sysEvent_t Sys_GetEvent( void ) {
	sysEvent_t event;

	memset( &event, 0, sizeof( event ) );
	return event;
}

/* No name is looked up, so heartbeats go nowhere. */
qboolean Sys_StringToAdr( const char *text, netadr_t *address ) { return qfalse; }
qboolean Sys_IsLANAddress( netadr_t address ) { return qtrue; }
void Sys_SendPacket( int length, const void *data, netadr_t to ) {}

/* A dedicated server waits here for a packet or its next frame (SV_Frame); the script's next step is both. */
void NET_Sleep( int msec ) {}

unsigned Checksum( const void *data, int size ) {
	const byte *next = data;
	unsigned sum = ~0u;
	int bit;

	for ( ; size > 0; size-- ) {
		sum ^= *next++;
		for ( bit = 0; bit < 8; bit++ ) {
			sum = ( sum >> 1 ) ^ ( sum & 1 ? 0xedb88320u : 0 );
		}
	}
	return ~sum;
}

/* The verbs of server_clients.c, and of server_bots.c in the program that has the bot library. */
int RunClientStep( int count, char **field );
#ifdef SQ3_SERVER_BOTS
int RunServerBotStep( int count, char **field );
#else
static int RunServerBotStep( int count, char **field ) { return 0; }
#endif

static void WriteVariable( const char *name ) {
	FlushPrints();
	fprintf( trace, "variable\t%s\t", name );
	WriteEscaped( Cvar_VariableString( name ) );
	fputc( '\n', trace );
}

/* What spawning left: every configstring, the entities and their baselines, and what the server set. */
static void WriteServer( void ) {
	static const char *names[] = { "mapname", "sv_mapChecksum", "sv_serverid", "nextmap", "sv_paks", "sv_pakNames",
		"sv_referencedPaks", "sv_referencedPakNames", "g_gametype", "sv_running" };
	int index, linked = 0;

	FlushPrints();
	for ( index = 0; index < MAX_CONFIGSTRINGS; index++ ) {
		if ( sv.configstrings[index][0] ) {
			fprintf( trace, "configstring\t%d\t", index );
			WriteEscaped( sv.configstrings[index] );
			fputc( '\n', trace );
		}
	}
	for ( index = 0; index < sv.num_entities; index++ ) {
		linked += SV_GentityNum( index )->r.linked;
	}
	fprintf( trace, "entities\t%d\t%d\t%d\t%d\n", sv.num_entities, linked, sv.gentitySize, sv.gameClientSize );
	for ( index = 0; index < MAX_GENTITIES; index++ ) {
		if ( sv.svEntities[index].baseline.number ) {
			fprintf( trace, "baseline\t%d\t%08x\n", index,
				Checksum( &sv.svEntities[index].baseline, sizeof( entityState_t ) ) );
		}
	}
	for ( index = 0; index < (int)( sizeof( names ) / sizeof( names[0] ) ); index++ ) {
		WriteVariable( names[index] );
	}
	fprintf( trace, "time\t%d\t%d\n", svs.time, sv.state );
}

int RunServerStep( int count, char **field ) {
	if ( !strcmp( field[0], "serverinit" ) ) {
		RegisterHostVariables();
		Cvar_Get( "vm_game", "1", CVAR_ARCHIVE );
		com_developer = Cvar_Get( "developer", "0", CVAR_TEMP );
		com_sv_running = Cvar_Get( "sv_running", "0", CVAR_ROM );
		/* What SV_Frame reads of Com_Init's own (common.c). */
		cl_paused = Cvar_Get( "cl_paused", "0", CVAR_ROM );
		sv_paused = Cvar_Get( "sv_paused", "0", CVAR_ROM );
		Netchan_Init( 0 );
		SV_Init();
	} else if ( !strcmp( field[0], "spawn" ) ) {
		SV_SpawnServer( field[1], qfalse );
		WriteServer();
	} else {
		return RunServerBotStep( count, field ) || RunClientStep( count, field );
	}
	return 1;
}
