/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what id's release doesn't have of the network protocol, which is protocol 71 and IPv6
addresses (D-13, D-15). The client holds both ends, so only its build has the command. Nothing in this file is part
of the Swift port.
*/
#ifndef DEDICATED

#include "../client/client.h"
#include "sq3_capture.h"

#include <stdio.h>

#define MAX_SLOTS 4
#define MAX_PACKETS 256
#define MAX_FIELDS 8

void SV_PacketEvent( netadr_t from, msg_t *msg );
void CL_CheckForResend( void );
void CL_Netchan_Transmit( netchan_t *chan, msg_t *msg );

typedef struct {
	byte data[MAX_MSGLEN];
	int size;
} packet_t;

static FILE *trace;
static netchan_t channels[MAX_SLOTS];
static packet_t packets[MAX_PACKETS];
static int packetCount;

static void WriteHexadecimal( const byte *data, int size ) {
	int index;

	for ( index = 0; index < size; index++ ) {
		fprintf( trace, "%02x", data[index] );
	}
	fputc( '\n', trace );
}

static int ReadHexadecimal( const char *text, byte *data ) {
	int size;
	unsigned value;

	for ( size = 0; sscanf( text + size * 2, "%2x", &value ) == 1; size++ ) {
		data[size] = value;
	}
	return size;
}

/* The same bytes as the body of a message in id's capture (network.c). */
static void FillPattern( byte *data, int size, int seed ) {
	int index;

	for ( index = 0; index < size; index++ ) {
		data[index] = index * 31 + ( index >> 7 ) + seed;
	}
}

/* Takes what one end sent off the loopback: a row for each packet, with its number and all of its bytes. */
static void WritePackets( netsrc_t receiver ) {
	netadr_t from;
	msg_t message;
	packet_t *packet = &packets[packetCount];

	MSG_InitOOB( &message, packet->data, sizeof( packet->data ) );
	while ( packetCount < MAX_PACKETS - 1 && NET_GetLoopPacket( receiver, &from, &message ) ) {
		packet->size = message.cursize;
		fprintf( trace, "packet\t%d\t", packetCount );
		WriteHexadecimal( packet->data, packet->size );
		packet = &packets[++packetCount];
		MSG_InitOOB( &message, packet->data, sizeof( packet->data ) );
	}
}

/* Channels 0 and 2 are a client's, 1 and 3 a server's. */
static int RunChannelStep( char **field ) {
	static byte data[MAX_MSGLEN];
	int slot = atoi( field[1] ) % MAX_SLOTS;
	netsrc_t end = slot & 1 ? NS_SERVER : NS_CLIENT;
	netchan_t *channel = &channels[slot];
	netadr_t address;
	msg_t message;

	memset( &address, 0, sizeof( address ) );
	address.type = NA_LOOPBACK;
	if ( !strcmp( field[0], "channel" ) ) {
		/* channel <slot> <port identifier> <challenge> */
		Cvar_Set2( "net_qport", field[2], qtrue );
		Netchan_Setup( end, channel, address, atoi( field[2] ), atoi( field[3] ), qfalse );
	} else if ( !strcmp( field[0], "sequences" ) ) {
		channel->outgoingSequence = atoi( field[2] );
		channel->incomingSequence = atoi( field[3] );
	} else if ( !strcmp( field[0], "send" ) ) {
		/* send <slot> <size> <seed> */
		FillPattern( data, atoi( field[2] ), atoi( field[3] ) );
		Netchan_Transmit( channel, atoi( field[2] ), data );
		WritePackets( end ^ 1 );
	} else if ( !strcmp( field[0], "sendmore" ) ) {
		Netchan_TransmitNextFragment( channel );
		WritePackets( end ^ 1 );
	} else if ( !strcmp( field[0], "receive" ) ) {
		/* receive <slot> <packet> <byte to change, or -1> */
		packet_t *packet = &packets[atoi( field[2] )];

		MSG_InitOOB( &message, data, sizeof( data ) );
		memcpy( data, packet->data, packet->size );
		message.cursize = packet->size;
		if ( atoi( field[3] ) >= 0 ) {
			data[atoi( field[3] )] ^= 1;
		}
		if ( Netchan_Process( channel, &message ) ) {
			fprintf( trace, "received\t%d\t%d\t%d\t", message.cursize - message.readcount, channel->incomingSequence,
				channel->dropped );
			WriteHexadecimal( data + message.readcount, message.cursize - message.readcount );
		} else {
			fputs( "received\tnothing\n", trace );
		}
	} else {
		return 0;
	}
	return 1;
}

/* Gives a packet to one end: the hexadecimal in a field, or the last one sent when it is empty. */
static void Deliver( const char *field, netsrc_t receiver ) {
	static byte data[MAX_MSGLEN];
	netadr_t from;
	msg_t message;

	memset( &from, 0, sizeof( from ) );
	from.type = NA_LOOPBACK;
	MSG_InitOOB( &message, data, sizeof( data ) );
	message.cursize = ReadHexadecimal( field, data );
	if ( !*field ) {
		message.cursize = packets[packetCount - 1].size;
		memcpy( data, packets[packetCount - 1].data, message.cursize );
	}
	( receiver == NS_SERVER ? SV_PacketEvent : CL_PacketEvent )( from, &message );
	WritePackets( receiver ^ 1 );
}

/* A client that wants to join the server that runs in this process. */
static int RunLobbyStep( char **field ) {
	if ( !strcmp( field[0], "lobby" ) ) {
		/* lobby <port identifier> <the client's challenge> */
		Cvar_Set2( "net_qport", field[1], qtrue );
		memset( &clc, 0, sizeof( clc ) );
		clc.state = CA_CONNECTING;
		clc.serverAddress.type = NA_LOOPBACK;
		clc.challenge = atoi( field[2] );
		cls.realtime = 10000;
		SQ3_SeedRandom();
	} else if ( !strcmp( field[0], "ask" ) ) {
		cls.realtime += 5000;
		CL_CheckForResend();
		WritePackets( NS_SERVER );
	} else if ( !strcmp( field[0], "toserver" ) ) {
		Deliver( field[1], NS_SERVER );
	} else if ( !strcmp( field[0], "toclient" ) ) {
		Deliver( field[1], NS_CLIENT );
		fprintf( trace, "client\t%d\t%d\t%d\n", clc.state, clc.challenge, clc.compat );
	} else if ( !strcmp( field[0], "clientsend" ) ) {
		/* clientsend <size> <seed>: with the end of the message that the client's own code adds. */
		static byte data[MAX_MSGLEN], body[MAX_MSGLEN];
		msg_t message;

		MSG_Init( &message, data, sizeof( data ) );
		FillPattern( body, atoi( field[1] ), atoi( field[2] ) );
		MSG_WriteData( &message, body, atoi( field[1] ) );
		CL_Netchan_Transmit( &clc.netchan, &message );
		WritePackets( NS_SERVER );
	} else {
		return 0;
	}
	return 1;
}

/* address <text>: its whole text and its text without the port. */
static void RunAddressStep( const char *text ) {
	netadr_t address;
	int isIPv6 = text[0] == '[' || ( strchr( text, ':' ) && strchr( strchr( text, ':' ) + 1, ':' ) );

	memset( &address, 0, sizeof( address ) );
	if ( NET_StringToAdr( text, &address, isIPv6 ? NA_IP6 : NA_IP ) ) {
		fprintf( trace, "address\t%s\t", NET_AdrToStringwPort( address ) );
		fprintf( trace, "%s\n", NET_AdrToString( address ) );
	} else {
		fputs( "address\tnone\n", trace );
	}
}

/*
sq3_network <script> <output>

Runs a script of the steps above. The output repeats each step after "> " and then has its rows, as id's captures do.
*/
static void SQ3_Network_f( void ) {
	char line[MAX_STRING_CHARS * 4];
	char *field[MAX_FIELDS];
	FILE *script = fopen( Cmd_Argv( 1 ), "rb" );
	int count;

	trace = fopen( Cmd_Argv( 2 ), "wb" );
	if ( !script || !trace ) {
		Com_Error( ERR_FATAL, "usage: sq3_network <script file> <output file>" );
	}
	while ( fgets( line, sizeof( line ), script ) ) {
		line[strcspn( line, "\n" )] = 0;
		fprintf( trace, "> %s\n", line );
		for ( count = 0; count < MAX_FIELDS; count++ ) {
			field[count] = "";
		}
		field[0] = line;
		for ( count = 1; count < MAX_FIELDS && ( field[count] = strchr( field[count - 1], '\t' ) ); count++ ) {
			*field[count]++ = 0;
		}
		for ( ; count < MAX_FIELDS; count++ ) {
			field[count] = "";
		}
		if ( !strcmp( field[0], "address" ) ) {
			RunAddressStep( field[1] );
		} else if ( !RunChannelStep( field ) && !RunLobbyStep( field ) ) {
			Com_Error( ERR_FATAL, "sq3_network: no verb %s", field[0] );
		}
	}
	fclose( script );
	fclose( trace );
	memset( &clc, 0, sizeof( clc ) );
}

void SQ3_RegisterNetworkCommand( void ) {
	Cmd_AddCommand( "sq3_network", SQ3_Network_f );
}

#endif
