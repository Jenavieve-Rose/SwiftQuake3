/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for a match of bots in id's server (sv_bot.c and the whole of
botlib/*.c, with the retail game module on id's interpreter). Only idcapture-server-bots links this file; it builds
server.c with SQ3_SERVER_BOTS, so the real sv_bot.c answers the server's and the game's calls to the bot library.

    botrandom <seed>             seeds the bot library's rand, the Windows C library's generator (as bots.c does)
    botcommand <text>            runs a console command at once (Cmd_ExecuteString), such as the game's `addbot`
    matchframes <count> <msec>   runs Com_Frame's server half `count` times: the command buffer, then SV_Frame

After each frame of `matchframes` the trace has, in this order:

    frame <number> <svs.time>
    entity <number> <eType> <linked> <pos.trType> <pos.trBase> <apos.trBase>          each entity the game uses
    client <number> <state> <origin> <velocity> <viewangles> <weapon> <health> <score>  each client in use

A vector is three floats, each as its bits in hexadecimal, separated by spaces. An entity counts as used when the game
gave it a number (s.number) or linked it. Each command a bot sends (BotClientCommand) is a row `botcommand <client>
<text>` where it happens; what the server and game print are `print` rows, as everywhere.
*/
#include "capture.h"
#include "server/server.h"
#include "game/bg_public.h"

extern void SV_ExecuteClientCommand( client_t *cl, const char *s, qboolean clientOK );

static unsigned botSeed;

/* The bot library's rand (idcapture.py): the Windows C library's, as id's Windows build had (bots.c). */
int Sq3_BotRandom( void ) {
	botSeed = botSeed * 214013 + 2531011;
	return ( botSeed >> 16 ) & 0x7fff;
}

/* No compact disc to look for: the data folder is the owner's (sv_bot.c's SV_BotInitBotLib asks). */
qboolean Sys_CheckCD( void ) { return qtrue; }

/* sv_bot.c's BotClientCommand runs a bot's command through this (idcapture.py), which writes it first. */
void Sq3_BotExecute( client_t *cl, const char *s, qboolean clientOK ) {
	char label[32];

	Com_sprintf( label, sizeof( label ), "botcommand\t%d", (int)( cl - svs.clients ) );
	WriteRow( label, s );
	SV_ExecuteClientCommand( cl, s, clientOK );
}

static void WriteVector( const float *vector ) {
	fprintf( trace, "\t%08x %08x %08x", *(const unsigned *)&vector[0], *(const unsigned *)&vector[1],
		*(const unsigned *)&vector[2] );
}

static void WriteFrame( int frame ) {
	sharedEntity_t *entity;
	playerState_t *player;
	int index;

	FlushPrints();
	fprintf( trace, "frame\t%d\t%d\n", frame, svs.time );
	for ( index = 0; index < sv.num_entities; index++ ) {
		entity = SV_GentityNum( index );
		if ( !entity->s.number && !entity->r.linked && index ) {
			continue;
		}
		fprintf( trace, "entity\t%d\t%d\t%d\t%d", index, entity->s.eType, entity->r.linked, entity->s.pos.trType );
		WriteVector( entity->s.pos.trBase );
		WriteVector( entity->s.apos.trBase );
		fputc( '\n', trace );
	}
	for ( index = 0; index < sv_maxclients->integer; index++ ) {
		if ( svs.clients[index].state == CS_FREE ) {
			continue;
		}
		player = SV_GameClientNum( index );
		fprintf( trace, "client\t%d\t%d", index, svs.clients[index].state );
		WriteVector( player->origin );
		WriteVector( player->velocity );
		WriteVector( player->viewangles );
		fprintf( trace, "\t%d\t%d\t%d\n", player->weapon, player->stats[STAT_HEALTH], player->persistant[PERS_SCORE] );
	}
}

int RunServerBotStep( int count, char **field ) {
	int frame, frames;

	if ( !strcmp( field[0], "botrandom" ) ) {
		botSeed = (unsigned)strtoul( field[1], NULL, 10 );
	} else if ( !strcmp( field[0], "botcommand" ) ) {
		Cmd_ExecuteString( field[1] );
	} else if ( !strcmp( field[0], "matchframes" ) ) {
		frames = atoi( field[1] );
		for ( frame = 0; frame < frames; frame++ ) {
			/* Com_Frame runs the command buffer before the server's frame (common.c). */
			Cbuf_Execute();
			SV_Frame( atoi( field[2] ) );
			WriteFrame( frame );
		}
	} else {
		return 0;
	}
	return 1;
}
