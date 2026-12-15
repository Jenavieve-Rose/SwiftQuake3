/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the clients of id's server (sv_client.c, sv_main.c), played
by the capture program over loopback. A player here is what the server sees of id's client, not the client itself,
which comes in Phase 8: its channel and scrambles are id's own (cl_net_chan.c), it writes its packets as CL_WritePacket
does (cl_input.c) and reads what it needs of the server's as CL_ParseServerMessage does (cl_parse.c). Its moves are
drawn from id's own Q_rand, so a step holds only a seed.

The `fixture` verb builds a server without a map, from numbers drawn the same way, for game-state messages that hold
no retail data.
*/
#include "capture.h"
#include "server/server.h"

#define MAX_PLAYERS 8

unsigned Checksum( const void *data, int size );
extern void CL_Netchan_Transmit( netchan_t *chan, msg_t *msg );
extern qboolean CL_Netchan_Process( netchan_t *chan, msg_t *msg );
extern void SV_CheckTimeouts( void );

/* The connection cl_net_chan.c scrambles with: the player being served is copied in and out of it. */
clientConnection_t clc;

/* What msg.c reads to show the client's parsing (cl_main.c), registered by the first player. */
cvar_t *cl_shownet;

typedef struct {
	clientConnection_t connection;
	int serverId;
} player_t;

static player_t players[MAX_PLAYERS];
static unsigned configstringSums[MAX_CONFIGSTRINGS];
static client_t fixtureClients[MAX_CLIENTS];

/* rand() in the server's files (idcapture.py), drawn from Q_rand so that a test can draw the same. */
int Sq3_Random( void ) {
	static int seed = 1999;

	return ( (unsigned)Q_rand( &seed ) >> 16 ) & 0x7fff;
}

/* A number from 0 to count - 1. */
static int Draw( int *seed, int count ) {
	return ( (unsigned)Q_rand( seed ) >> 16 ) % count;
}

static netadr_t Loopback( void ) {
	netadr_t address;

	memset( &address, 0, sizeof( address ) );
	address.type = NA_LOOPBACK;
	return address;
}

static void WriteDatagram( const char *label, int player, const byte *data, int size ) {
	FlushPrints();
	fprintf( trace, "%s\t%d\t%d\t%08x\n", label, player, size, Checksum( data, size ) );
}

/* Gives the server every packet the players sent, as SV_PacketEvent receives them. */
static void DeliverToServer( int player ) {
	static byte data[MAX_MSGLEN];
	netadr_t from;
	msg_t message;

	MSG_Init( &message, data, sizeof( data ) );
	while ( NET_GetLoopPacket( NS_SERVER, &from, &message ) ) {
		WriteDatagram( "toserver", player, data, message.cursize );
		SV_PacketEvent( from, &message );
		MSG_Init( &message, data, sizeof( data ) );
	}
}

/* Reads a game state (CL_ParseGamestate) for the server id, the player's number and the checksum feed. */
static void ParseGameState( int player, msg_t *message ) {
	entityState_t null, state;
	int command, configstrings = 0, baselines = 0, number, clientNum;

	memset( &null, 0, sizeof( null ) );
	clc.serverCommandSequence = MSG_ReadLong( message );
	while ( ( command = MSG_ReadByte( message ) ) != svc_EOF ) {
		if ( command == svc_configstring ) {
			number = MSG_ReadShort( message );
			if ( number == CS_SYSTEMINFO ) {
				players[player].serverId = atoi( Info_ValueForKey( MSG_ReadBigString( message ), "sv_serverid" ) );
			} else {
				MSG_ReadBigString( message );
			}
			configstrings++;
		} else if ( command == svc_baseline ) {
			number = MSG_ReadBits( message, GENTITYNUM_BITS );
			MSG_ReadDeltaEntity( message, &null, &state, number );
			baselines++;
		} else {
			WriteRow( "error", "bad game state" );
			return;
		}
	}
	clientNum = MSG_ReadLong( message );
	clc.checksumFeed = MSG_ReadLong( message );
	FlushPrints();
	fprintf( trace, "gamestate\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n", player, clc.serverCommandSequence, configstrings, baselines,
		clientNum, clc.checksumFeed, players[player].serverId );
}

/* Reads the start of a message from the server (CL_ParseServerMessage): its server commands and any game state. */
static void ParseServerMessage( int player, msg_t *message ) {
	int command, sequence;
	const char *text;

	MSG_Bitstream( message );
	clc.reliableAcknowledge = MSG_ReadLong( message );
	if ( clc.reliableAcknowledge < clc.reliableSequence - MAX_RELIABLE_COMMANDS ) {
		clc.reliableAcknowledge = clc.reliableSequence;
	}
	while ( ( command = MSG_ReadByte( message ) ) == svc_serverCommand || command == svc_gamestate ) {
		if ( command == svc_gamestate ) {
			ParseGameState( player, message );
			continue;
		}
		sequence = MSG_ReadLong( message );
		text = MSG_ReadString( message );
		if ( clc.serverCommandSequence < sequence ) {
			clc.serverCommandSequence = sequence;
			Q_strncpyz( clc.serverCommands[sequence & ( MAX_RELIABLE_COMMANDS - 1 )], text, MAX_STRING_CHARS );
		}
	}
}

/* Takes every packet the server sent to the player (CL_PacketEvent). A lost packet is only written down: the player
   never reads it, so it keeps acknowledging the last one it had. */
static void DeliverToPlayer( int player, int lose ) {
	static byte data[MAX_MSGLEN + 1];
	netadr_t from;
	msg_t message;

	MSG_Init( &message, data, MAX_MSGLEN );
	while ( NET_GetLoopPacket( NS_CLIENT, &from, &message ) ) {
		WriteDatagram( lose ? "lost" : "toclient", player, data, message.cursize );
		if ( lose ) {
		} else if ( message.cursize >= 4 && *(int *)data == -1 ) {
			data[message.cursize] = 0;
			FlushPrints();
			fprintf( trace, "oob\t%d\t", player );
			WriteEscaped( (const char *)data + 4 );
			fputc( '\n', trace );
		} else {
			clc = players[player].connection;
			if ( CL_Netchan_Process( &clc.netchan, &message ) ) {
				clc.serverMessageSequence = LittleLong( *(int *)message.data );
				ParseServerMessage( player, &message );
			}
			players[player].connection = clc;
		}
		MSG_Init( &message, data, MAX_MSGLEN );
	}
}

/* Sends a connection request as CL_CheckForResend does, with no challenge: loopback needs none. */
static void Connect( int player, int port, const char *userinfo ) {
	char info[MAX_INFO_STRING], data[MAX_INFO_STRING + 16];
	int length;

	cl_shownet = Cvar_Get( "cl_shownet", "0", CVAR_TEMP );
	memset( &players[player], 0, sizeof( players[player] ) );
	Netchan_Setup( NS_CLIENT, &players[player].connection.netchan, Loopback(), port );
	Q_strncpyz( info, userinfo, sizeof( info ) );
	Info_SetValueForKey( info, "protocol", va( "%i", PROTOCOL_VERSION ) );
	Info_SetValueForKey( info, "qport", va( "%i", port ) );
	Info_SetValueForKey( info, "challenge", va( "%i", 0 ) );
	Com_sprintf( data, sizeof( data ), "connect \"%s\"", info );
	length = strlen( data );
	NET_OutOfBandData( NS_CLIENT, Loopback(), (byte *)data, length );
}

/* A move drawn from the seed: the angles, buttons, weapon and speeds. */
static void DrawMove( usercmd_t *move, int time, int *seed ) {
	int axis;

	memset( move, 0, sizeof( *move ) );
	move->serverTime = time;
	for ( axis = 0; axis < 3; axis++ ) {
		move->angles[axis] = Draw( seed, 65536 );
	}
	move->buttons = Draw( seed, 256 );
	move->weapon = Draw( seed, 10 );
	move->forwardmove = Draw( seed, 255 ) - 127;
	move->rightmove = Draw( seed, 255 ) - 127;
	move->upmove = Draw( seed, 255 ) - 127;
}

/* Sends a packet as CL_WritePacket does: the acknowledgements, the unacknowledged commands, then `count` moves. */
static void Send( int player, int count, int isDelta, int firstTime, int step, int seed ) {
	static byte data[MAX_MSGLEN];
	usercmd_t null, moves[MAX_PACKET_USERCMDS], *previous = &null;
	msg_t message;
	int index, key;

	clc = players[player].connection;
	/* MSG_Init leaves the buffer as it was, and a message that ends on a whole byte carries one byte more that
	   nothing wrote: id's client sends whatever its stack held there. The harness sends 0, as the port's player
	   does. The server never reads that byte. */
	memset( data, 0, sizeof( data ) );
	MSG_Init( &message, data, sizeof( data ) );
	MSG_Bitstream( &message );
	MSG_WriteLong( &message, players[player].serverId );
	MSG_WriteLong( &message, clc.serverMessageSequence );
	MSG_WriteLong( &message, clc.serverCommandSequence );
	for ( index = clc.reliableAcknowledge + 1; index <= clc.reliableSequence; index++ ) {
		MSG_WriteByte( &message, clc_clientCommand );
		MSG_WriteLong( &message, index );
		MSG_WriteString( &message, clc.reliableCommands[index & ( MAX_RELIABLE_COMMANDS - 1 )] );
	}
	if ( count >= 1 ) {
		MSG_WriteByte( &message, isDelta ? clc_move : clc_moveNoDelta );
		MSG_WriteByte( &message, count );
		key = clc.checksumFeed ^ clc.serverMessageSequence
			^ Com_HashKey( clc.serverCommands[clc.serverCommandSequence & ( MAX_RELIABLE_COMMANDS - 1 )], 32 );
		memset( &null, 0, sizeof( null ) );
		for ( index = 0; index < count; index++ ) {
			DrawMove( &moves[index], firstTime + index * step, &seed );
			MSG_WriteDeltaUsercmdKey( &message, key, previous, &moves[index] );
			previous = &moves[index];
		}
	}
	/* id's channel writes the port the program was started with (net_qport): each player has its own. Setting the
	   variable would print a developer's line, which is the harness's, not the server's. */
	Cvar_Get( "net_qport", "0", CVAR_INIT )->integer = clc.netchan.qport;
	CL_Netchan_Transmit( &clc.netchan, &message );
	players[player].connection = clc;
}

/* What every client in use looks like to the server, and the configstrings that changed. */
static void WriteClients( void ) {
	client_t *client;
	unsigned sum;
	int index, number;

	FlushPrints();
	/* A server shut down (SV_Shutdown) has freed its clients. */
	for ( number = 0; svs.clients && number < sv_maxclients->integer; number++ ) {
		client = &svs.clients[number];
		if ( client->state == CS_FREE ) {
			continue;
		}
		fprintf( trace, "client\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n", number,
			client->state, client->rate, client->snapshotMsec, client->reliableSequence, client->reliableAcknowledge,
			client->reliableSent, client->lastClientCommand, client->messageAcknowledge, client->gamestateMessageNum,
			client->deltaMessage, client->lastUsercmd.serverTime, client->lastPacketTime, client->lastConnectTime,
			client->nextSnapshotTime, client->timeoutCount, client->nextReliableTime, client->netchan.outgoingSequence,
			client->netchan.incomingSequence );
		fprintf( trace, "name\t%d\t", number );
		WriteEscaped( client->name );
		fprintf( trace, "\nuserinfo\t%d\t", number );
		WriteEscaped( client->userinfo );
		fputc( '\n', trace );
		for ( index = client->reliableAcknowledge + 1; index <= client->reliableSequence; index++ ) {
			fprintf( trace, "servercommand\t%d\t%d\t", number, index );
			WriteEscaped( client->reliableCommands[index & ( MAX_RELIABLE_COMMANDS - 1 )] );
			fputc( '\n', trace );
		}
		if ( client->state == CS_ACTIVE ) {
			fprintf( trace, "player\t%d\t%08x\n", number, Checksum( SV_GameClientNum( number ), sizeof( playerState_t ) ) );
		}
	}
	for ( index = 0; sv.configstrings[0] && index < MAX_CONFIGSTRINGS; index++ ) {
		sum = Checksum( sv.configstrings[index], strlen( sv.configstrings[index] ) );
		if ( sum != configstringSums[index] ) {
			configstringSums[index] = sum;
			fprintf( trace, "configstring\t%d\t", index );
			WriteEscaped( sv.configstrings[index] );
			fputc( '\n', trace );
		}
	}
}

/* A server without a map: `clients` slots, configstrings and baselines every `every`th number, text up to `length`,
   and origins for every fourth baseline. */
static void BuildFixture( int seed, int clients, int every, int length ) {
	char text[BIG_INFO_STRING];
	entityState_t *baseline;
	int index, size, letter;

	svs.clients = fixtureClients;
	memset( fixtureClients, 0, sizeof( fixtureClients ) );
	sv_maxclients->integer = clients;
	for ( index = 0; index < MAX_CONFIGSTRINGS; index++ ) {
		size = index % every ? 0 : 1 + Draw( &seed, length );
		for ( letter = 0; letter < size; letter++ ) {
			text[letter] = 'a' + Draw( &seed, 26 );
		}
		text[size] = 0;
		sv.configstrings[index] = CopyString( text );
	}
	memset( sv.svEntities, 0, sizeof( sv.svEntities ) );
	for ( index = 1; index < MAX_GENTITIES; index++ ) {
		if ( index % every ) {
			continue;
		}
		baseline = &sv.svEntities[index].baseline;
		baseline->number = index;
		baseline->eType = Draw( &seed, 13 );
		baseline->modelindex = Draw( &seed, 256 );
		for ( letter = 0; letter < 3 && index % 4 == 0; letter++ ) {
			baseline->origin[letter] = Draw( &seed, 8192 ) - 4096;
		}
	}
	sv.checksumFeed = Q_rand( &seed );
}

/* Writes what the server sent the fixture's player, byte for byte: a fixture holds no retail data. */
static void WriteFixturePackets( void ) {
	static byte data[MAX_MSGLEN];
	netadr_t from;
	msg_t message;
	int index;

	MSG_Init( &message, data, sizeof( data ) );
	while ( NET_GetLoopPacket( NS_CLIENT, &from, &message ) ) {
		FlushPrints();
		fprintf( trace, "packet\t%d\t", message.cursize );
		for ( index = 0; index < message.cursize; index++ ) {
			fprintf( trace, "%02x", data[index] );
		}
		fputc( '\n', trace );
		MSG_Init( &message, data, sizeof( data ) );
	}
}

/* Puts a client of the fixture on a loopback channel, connected and with nothing sent yet. */
static void ConnectFixtureClient( int number, int port ) {
	client_t *client = &svs.clients[number];

	memset( client, 0, sizeof( *client ) );
	Netchan_Setup( NS_SERVER, &client->netchan, Loopback(), port );
	client->netchan_end_queue = &client->netchan_start_queue;
	client->state = CS_CONNECTED;
	client->gamestateMessageNum = -1;
	Q_strncpyz( client->name, va( "fixture%d", number ), sizeof( client->name ) );
}

int RunClientStep( int count, char **field ) {
	int player = count > 1 ? atoi( field[1] ) : 0;

	if ( !strcmp( field[0], "playerconnect" ) ) {
		Connect( player, atoi( field[2] ), field[3] );
	} else if ( !strcmp( field[0], "playercommand" ) ) {
		/* A reliable command, as CL_AddReliableCommand queues it. */
		players[player].connection.reliableSequence++;
		Q_strncpyz( players[player].connection.reliableCommands[players[player].connection.reliableSequence
			& ( MAX_RELIABLE_COMMANDS - 1 )], field[2], MAX_STRING_CHARS );
		return 1;
	} else if ( !strcmp( field[0], "playerlose" ) ) {
		/* The player takes every command as received, so the next one leaves a gap. */
		players[player].connection.reliableAcknowledge = players[player].connection.reliableSequence;
		return 1;
	} else if ( !strcmp( field[0], "playerserverid" ) ) {
		players[player].serverId = atoi( field[2] );
		return 1;
	} else if ( !strcmp( field[0], "playersend" ) ) {
		Send( player, atoi( field[2] ), atoi( field[3] ), atoi( field[4] ), atoi( field[5] ), atoi( field[6] ) );
	} else if ( !strcmp( field[0], "frametime" ) ) {
		/* The time of the frame a map is spawned in, which becomes the server id. */
		com_frameTime = atoi( field[1] );
		return 1;
	} else if ( !strcmp( field[0], "playerfragments" ) ) {
		/* The rest of a message too long for one packet, as SV_SendClientMessages sends it, a fragment a frame. */
		while ( svs.clients[atoi( field[2] )].netchan.unsentFragments ) {
			SV_Netchan_TransmitNextFragment( &svs.clients[atoi( field[2] )] );
		}
	} else if ( !strcmp( field[0], "serverframe" ) ) {
		/* A server frame of so many milliseconds (SV_Frame), whose packets the player gets or loses. */
		SV_Frame( atoi( field[2] ) );
		DeliverToPlayer( player, atoi( field[3] ) );
		WriteClients();
		return 1;
	} else if ( !strcmp( field[0], "operator" ) ) {
		/* An operator's command at the server's console, whose packets the player gets. */
		Cmd_ExecuteString( field[2] );
	} else if ( !strcmp( field[0], "execute" ) ) {
		/* The commands the server and its game queued for the console (Cbuf_Execute). */
		Cbuf_Execute();
	} else if ( !strcmp( field[0], "servertime" ) ) {
		svs.time = atoi( field[1] );
		return 1;
	} else if ( !strcmp( field[0], "timeouts" ) ) {
		SV_CheckTimeouts();
		player = -1;
	} else if ( !strcmp( field[0], "servercommand" ) ) {
		SV_SendServerCommand( player < 0 ? NULL : &svs.clients[player], "%s", field[2] );
		player = -1;
	} else if ( !strcmp( field[0], "dropclient" ) ) {
		SV_DropClient( &svs.clients[player], field[2] );
		player = -1;
	} else if ( !strcmp( field[0], "fixture" ) ) {
		BuildFixture( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ), atoi( field[4] ) );
		return 1;
	} else if ( !strcmp( field[0], "fixtureclient" ) ) {
		ConnectFixtureClient( player, atoi( field[2] ) );
		return 1;
	} else if ( !strcmp( field[0], "gamestate" ) ) {
		SV_SendClientGameState( &svs.clients[player] );
		WriteFixturePackets();
		return 1;
	} else if ( !strcmp( field[0], "nextfragment" ) ) {
		/* id sends whatever follows the last fragment when there is none, as SV_SendClientMessages never asks then. */
		if ( svs.clients[player].netchan.unsentFragments ) {
			SV_Netchan_TransmitNextFragment( &svs.clients[player] );
		}
		WriteFixturePackets();
		return 1;
	} else {
		return 0;
	}
	if ( player >= 0 ) {
		DeliverToServer( player );
		DeliverToPlayer( player, 0 );
	}
	WriteClients();
	return 1;
}
