/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for a connection between id's client and id's server: the
scrambles (cl_net_chan.c, sv_net_chan.c) and the packets outside the channel (cl_main.c, sv_main.c, sv_client.c).
*/
#include "capture.h"
#include "server/server.h"
#include "network.h"

#define MAX_TEST_CLIENTS 4

extern void CL_Netchan_Transmit( netchan_t *chan, msg_t *msg );
extern void CL_Netchan_TransmitNextFragment( netchan_t *chan );
extern qboolean CL_Netchan_Process( netchan_t *chan, msg_t *msg );
extern void CL_ConnectionlessPacket( netadr_t from, msg_t *msg );
extern void CL_CheckForResend( void );
extern void CL_Rcon_f( void );
extern void SV_ConnectionlessPacket( netadr_t from, msg_t *msg );
extern cvar_t *rcon_client_password, *rconAddress, *cl_serverStatusResendTime;

static client_t testClients[MAX_TEST_CLIENTS];
static playerState_t testPlayer;
static sharedEntity_t testEntity;
static byte messageData[MAX_MSGLEN * 2];

/* What the linked files ask of the rest of the engine. */
playerState_t *SV_GameClientNum( int number ) { return &testPlayer; }
sharedEntity_t *SV_GentityNum( int number ) { return &testEntity; }
qboolean Sys_IsLANAddress( netadr_t address ) { return qtrue; }
int QDECL VM_Call( vm_t *vm, int command, ... ) { return 0; }
void SV_Heartbeat_f( void ) {}

qboolean Sys_StringToAdr( const char *text, netadr_t *address ) {
	unsigned byte[4];
	int index;

	if ( sscanf( text, "%u.%u.%u.%u", &byte[0], &byte[1], &byte[2], &byte[3] ) != 4 ) {
		return qfalse;
	}
	address->type = NA_IP;
	for ( index = 0; index < 4; index++ ) {
		address->ip[index] = byte[index];
	}
	return qtrue;
}

netadr_t NetworkAddress( int isClient ) {
	netadr_t address;

	memset( &address, 0, sizeof( address ) );
	NET_StringToAdr( isClient ? "10.0.0.2:27961" : "10.0.0.1:27960", &address );
	return address;
}

/* The datagrams sent since the last such row, whole. */
static void WritePackets( void ) {
	FlushPrints();
	for ( ; datagramsWritten < datagramCount; datagramsWritten++ ) {
		fprintf( trace, "packet\t%d\t", datagramsWritten );
		WriteHexadecimal( datagrams[datagramsWritten].data, datagrams[datagramsWritten].length );
		fputc( '\n', trace );
	}
}

/* connection <challenge> <port identifier>: both ends of an accepted connection. */
static void StartConnection( int challenge, int port ) {
	StartPort( port );
	memset( &clc, 0, sizeof( clc ) );
	memset( testClients, 0, sizeof( testClients ) );
	clc.challenge = testClients[0].challenge = challenge;
	Netchan_Setup( NS_CLIENT, &clc.netchan, NetworkAddress( 0 ), port );
	Netchan_Setup( NS_SERVER, &testClients[0].netchan, NetworkAddress( 1 ), port );
	testClients[0].netchan_end_queue = &testClients[0].netchan_start_queue;
}

static void WriteSent( const netchan_t *channel ) {
	FlushPrints();
	for ( ; datagramsWritten < datagramCount; datagramsWritten++ ) {
		fprintf( trace, "datagram\t%d\t%d\t%08x\n", datagramsWritten, datagrams[datagramsWritten].length,
			Checksum( datagrams[datagramsWritten].data, datagrams[datagramsWritten].length ) );
	}
	fprintf( trace, "unsent\t%d\t%d\n", channel->unsentFragments, channel->outgoingSequence );
}

static void StartMessage( msg_t *message ) {
	memset( messageData, 0, sizeof( messageData ) );
	MSG_Init( message, messageData, MAX_MSGLEN );
}

static void WriteBody( msg_t *message, int size, int seed ) {
	static byte body[MAX_MSGLEN];

	FillPattern( body, size, seed );
	MSG_WriteData( message, body, size );
}

static void WriteReceived( qboolean isWhole, const msg_t *message ) {
	FlushPrints();
	if ( isWhole ) {
		fprintf( trace, "received\t%d\t%08x\n", message->cursize - message->readcount,
			Checksum( messageData + message->readcount, message->cursize - message->readcount ) );
	} else {
		WriteRow( "received", "nothing" );
	}
}

static int RunScrambleStep( char **field ) {
	client_t *client = &testClients[0];
	msg_t message;

	StartMessage( &message );
	if ( !strcmp( field[0], "connection" ) ) {
		StartConnection( strtoll( field[1], NULL, 10 ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "clientcommand" ) ) {
		/* A reliable command from the client: the client keeps it by number, the server the last it ran. */
		Q_strncpyz( clc.reliableCommands[atoi( field[1] ) & ( MAX_RELIABLE_COMMANDS - 1 )], field[2], MAX_STRING_CHARS );
		Q_strncpyz( client->lastClientCommandString, field[2], MAX_STRING_CHARS );
	} else if ( !strcmp( field[0], "servercommand" ) ) {
		Q_strncpyz( client->reliableCommands[atoi( field[1] ) & ( MAX_RELIABLE_COMMANDS - 1 )], field[2], MAX_STRING_CHARS );
		Q_strncpyz( clc.serverCommands[atoi( field[1] ) & ( MAX_RELIABLE_COMMANDS - 1 )], field[2], MAX_STRING_CHARS );
	} else if ( !strcmp( field[0], "clientsend" ) ) {
		MSG_WriteLong( &message, strtoll( field[1], NULL, 10 ) );
		MSG_WriteLong( &message, strtoll( field[2], NULL, 10 ) );
		MSG_WriteLong( &message, strtoll( field[3], NULL, 10 ) );
		WriteBody( &message, atoi( field[4] ), atoi( field[5] ) );
		CL_Netchan_Transmit( &clc.netchan, &message );
		WriteSent( &clc.netchan );
	} else if ( !strcmp( field[0], "clientsendmore" ) ) {
		CL_Netchan_TransmitNextFragment( &clc.netchan );
		WriteSent( &clc.netchan );
	} else if ( !strcmp( field[0], "serversend" ) ) {
		MSG_WriteLong( &message, strtoll( field[1], NULL, 10 ) );
		WriteBody( &message, atoi( field[2] ), atoi( field[3] ) );
		SV_Netchan_Transmit( client, &message );
		WriteSent( &client->netchan );
	} else if ( !strcmp( field[0], "serversendmore" ) ) {
		SV_Netchan_TransmitNextFragment( client );
		WriteSent( &client->netchan );
	} else if ( !strcmp( field[0], "serverreceive" ) || !strcmp( field[0], "clientreceive" ) ) {
		message.cursize = datagrams[atoi( field[1] )].length;
		memcpy( messageData, datagrams[atoi( field[1] )].data, message.cursize );
		WriteReceived( field[0][0] == 's' ? SV_Netchan_Process( client, &message )
			: CL_Netchan_Process( &clc.netchan, &message ), &message );
	} else {
		return 0;
	}
	return 1;
}

/* The variables SV_Init, CL_Init and Com_Init register, for what the packets read. */
static void RegisterVariables( void ) {
	RegisterHostVariables();
	Cvar_Get( "protocol", va( "%i", PROTOCOL_VERSION ), CVAR_SERVERINFO | CVAR_ROM );
	sv_gametype = Cvar_Get( "g_gametype", "0", CVAR_SERVERINFO | CVAR_LATCH );
	sv_mapname = Cvar_Get( "mapname", "nomap", CVAR_SERVERINFO | CVAR_ROM );
	sv_privateClients = Cvar_Get( "sv_privateClients", "0", CVAR_SERVERINFO );
	sv_hostname = Cvar_Get( "sv_hostname", "noname", CVAR_SERVERINFO | CVAR_ARCHIVE );
	sv_maxclients = Cvar_Get( "sv_maxclients", "4", CVAR_SERVERINFO | CVAR_LATCH );
	sv_minPing = Cvar_Get( "sv_minPing", "0", CVAR_ARCHIVE | CVAR_SERVERINFO );
	sv_maxPing = Cvar_Get( "sv_maxPing", "0", CVAR_ARCHIVE | CVAR_SERVERINFO );
	sv_pure = Cvar_Get( "sv_pure", "1", CVAR_SYSTEMINFO );
	sv_rconPassword = Cvar_Get( "rconPassword", "", CVAR_TEMP );
	sv_privatePassword = Cvar_Get( "sv_privatePassword", "", CVAR_TEMP );
	sv_reconnectlimit = Cvar_Get( "sv_reconnectlimit", "3", 0 );
	sv_lanForceRate = Cvar_Get( "sv_lanForceRate", "1", CVAR_ARCHIVE );
	rcon_client_password = Cvar_Get( "rconPassword", "", CVAR_TEMP );
	rconAddress = Cvar_Get( "rconAddress", "", 0 );
	cl_serverStatusResendTime = Cvar_Get( "cl_serverStatusResendTime", "750", 0 );
	Cvar_Get( "name", "UnnamedPlayer", CVAR_USERINFO | CVAR_ARCHIVE );
	Cvar_Get( "rate", "3000", CVAR_USERINFO | CVAR_ARCHIVE );
	Cvar_Get( "snaps", "20", CVAR_USERINFO | CVAR_ARCHIVE );
	Cvar_Get( "password", "", CVAR_USERINFO );
}

/* lobby <port identifier>: a running server with no clients, and a client that asks it for a challenge. */
static void OpenLobby( int port ) {
	RegisterVariables();
	StartPort( port );
	memset( &clc, 0, sizeof( clc ) );
	memset( &svs, 0, sizeof( svs ) );
	memset( testClients, 0, sizeof( testClients ) );
	svs.clients = testClients;
	svs.time = 5000;
	cls.state = CA_CONNECTING;
	cls.realtime = 10000;
	clc.serverAddress = NetworkAddress( 0 );
}

/* Gives a packet to one end: the hexadecimal in a field, or the last one sent when it is empty. */
static void Deliver( const char *field, int isToServer ) {
	msg_t message;

	StartMessage( &message );
	message.cursize = ReadHexadecimal( field, messageData );
	if ( !*field ) {
		message.cursize = datagrams[datagramCount - 1].length;
		memcpy( messageData, datagrams[datagramCount - 1].data, message.cursize );
	}
	( isToServer ? SV_ConnectionlessPacket : CL_ConnectionlessPacket )( NetworkAddress( isToServer ), &message );
	WritePackets();
}

static int RunLobbyStep( char **field ) {
	if ( !strcmp( field[0], "lobby" ) ) {
		OpenLobby( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "ask" ) ) {
		/* The next request for a challenge or a connection. */
		cls.realtime += 5000;
		CL_CheckForResend();
		WritePackets();
	} else if ( !strcmp( field[0], "toserver" ) ) {
		Deliver( field[1], 1 );
	} else if ( !strcmp( field[0], "toclient" ) ) {
		Deliver( field[1], 0 );
		fprintf( trace, "client\t%d\t%d\n", cls.state, clc.challenge );
	} else if ( !strcmp( field[0], "players" ) ) {
		testPlayer.persistant[PERS_SCORE] = atoi( field[1] );
		testClients[0].ping = atoi( field[2] );
	} else if ( !strcmp( field[0], "rcon" ) ) {
		Cmd_TokenizeString( va( "rcon %s", field[1] ) );
		CL_Rcon_f();
		WritePackets();
	} else if ( !strcmp( field[0], "address" ) ) {
		netadr_t address;

		memset( &address, 0, sizeof( address ) );
		WriteRow( "address", NET_StringToAdr( field[1], &address ) ? NET_AdrToString( address ) : "none" );
	} else {
		return 0;
	}
	return 1;
}

int RunConnectionStep( int count, char **field ) {
	return RunScrambleStep( field ) || RunLobbyStep( field );
}
