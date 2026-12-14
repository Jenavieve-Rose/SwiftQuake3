/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's messages (msg.c, huffman.c) and for the channel
between two machines (net_chan.c).

network.py makes the script. The states are given as their structures' 32-bit words, `index=hexadecimal` for each
that isn't zero.
*/
#include "capture.h"
#include "network.h"

#define MAX_CHANNELS 4
#define STATE_WORDS 128

extern cvar_t *cl_shownet;
extern void MSG_WriteDeltaUsercmdKey( msg_t *msg, int key, usercmd_t *from, usercmd_t *to );
extern void MSG_ReadDeltaUsercmdKey( msg_t *msg, int key, usercmd_t *from, usercmd_t *to );

datagram_t datagrams[MAX_DATAGRAMS];
int datagramCount, datagramsWritten;

static byte messageData[MAX_MSGLEN * 2];
static netchan_t channels[MAX_CHANNELS];

unsigned Checksum( const byte *data, int size ) {
	unsigned sum = ~0u;
	int bit;

	for ( ; size > 0; size-- ) {
		sum ^= *data++;
		for ( bit = 0; bit < 8; bit++ ) {
			sum = ( sum >> 1 ) ^ ( sum & 1 ? 0xedb88320u : 0 );
		}
	}
	return ~sum;
}

void WriteHexadecimal( const byte *data, int size ) {
	while ( size-- > 0 ) {
		fprintf( trace, "%02x", *data++ );
	}
}

int ReadHexadecimal( const char *text, byte *data ) {
	int size = strlen( text ) / 2, index;
	unsigned value;

	for ( index = 0; index < size; index++ ) {
		sscanf( text + index * 2, "%2x", &value );
		data[index] = value;
	}
	return size;
}

void FillPattern( byte *data, int size, int seed ) {
	int index;

	for ( index = 0; index < size; index++ ) {
		data[index] = index * 31 + ( index >> 7 ) + seed;
	}
}

/* Everything id's code sends to another machine is kept here, for a later step to deliver. */
void Sys_SendPacket( int length, const void *data, netadr_t to ) {
	datagram_t *datagram = &datagrams[datagramCount++];

	if ( datagramCount > MAX_DATAGRAMS ) {
		fprintf( stderr, "idcapture: too many datagrams\n" );
		exit( 1 );
	}
	datagram->length = length;
	memcpy( datagram->data, data, length );
}

/* A row for each datagram sent since the last: its number, its size, its checksum and its first bytes. */
static void WriteDatagrams( void ) {
	FlushPrints();
	for ( ; datagramsWritten < datagramCount; datagramsWritten++ ) {
		datagram_t *datagram = &datagrams[datagramsWritten];

		fprintf( trace, "datagram\t%d\t%d\t%08x\t", datagramsWritten, datagram->length,
			Checksum( datagram->data, datagram->length ) );
		WriteHexadecimal( datagram->data, datagram->length < 16 ? datagram->length : 16 );
		fputc( '\n', trace );
	}
}

/* id sets the port identifier once for each start of the engine. Here it changes with the connection. */
void StartPort( int port ) {
	Netchan_Init( port );
	Cvar_Set2( "net_qport", va( "%i", port & 0xffff ), qtrue );
}

static void StartMessage( msg_t *message, int isBytes ) {
	memset( messageData, 0, sizeof( messageData ) );
	( isBytes ? MSG_InitOOB : MSG_Init )( message, messageData, MAX_MSGLEN );
}

static void WriteMessage( const msg_t *message ) {
	FlushPrints();
	fprintf( trace, "message\t%d\t", message->cursize );
	WriteHexadecimal( message->data, message->cursize );
	fputc( '\n', trace );
}

static void BeginReading( msg_t *message, int isBytes ) {
	( isBytes ? MSG_BeginReadingOOB : MSG_BeginReading )( message );
}

/* The values read, up to the first that id counts as past the end. */
static void ReadBack( msg_t *message, const char *widths, int isBytes ) {
	int value, width;

	BeginReading( message, isBytes );
	fputs( "read\t", trace );
	for ( ; *widths; widths += strcspn( widths, " " ), widths += *widths == ' ' ) {
		width = atoi( strchr( widths, ':' ) ? strchr( widths, ':' ) + 1 : widths );
		value = MSG_ReadBits( message, width );
		if ( message->readcount > message->cursize ) {
			fputs( "end", trace );
			break;
		}
		fprintf( trace, "%d ", value );
	}
	fprintf( trace, "\t%d\n", message->bit );
}

/* bits <is bytes> <value:width …>, readbits <is bytes> <hexadecimal> <width …>, fillbytes <size> <count> */
static int RunBitStep( char **field ) {
	msg_t message;
	const char *next;

	StartMessage( &message, atoi( field[1] ) );
	if ( !strcmp( field[0], "bits" ) ) {
		for ( next = field[2]; *next; next += strcspn( next, " " ), next += *next == ' ' ) {
			MSG_WriteBits( &message, strtoll( next, NULL, 10 ), atoi( strchr( next, ':' ) + 1 ) );
		}
		WriteMessage( &message );
		ReadBack( &message, field[2], atoi( field[1] ) );
	} else if ( !strcmp( field[0], "readbits" ) ) {
		message.cursize = ReadHexadecimal( field[2], messageData );
		ReadBack( &message, field[3], atoi( field[1] ) );
	} else if ( !strcmp( field[0], "fillbytes" ) ) {
		int index;

		StartMessage( &message, 0 );
		message.maxsize = atoi( field[1] );
		for ( index = 0; index < atoi( field[2] ); index++ ) {
			MSG_WriteByte( &message, index );
		}
		fprintf( trace, "overflowed\t%d\n", message.overflowed );
		WriteMessage( &message );
	} else {
		return 0;
	}
	return 1;
}

static int RunTextMessageStep( char **field ) {
	msg_t message;

	if ( !strcmp( field[0], "writetext" ) ) {
		StartMessage( &message, 0 );
		MSG_WriteString( &message, field[1] );
		MSG_WriteBigString( &message, field[1] );
		WriteMessage( &message );
	} else if ( !strcmp( field[0], "longtext" ) ) {
		static char text[10000];

		memset( text, 'a', sizeof( text ) );
		text[atoi( field[1] )] = 0;
		StartMessage( &message, 0 );
		MSG_WriteString( &message, text );
		fprintf( trace, "sizes\t%d\t", message.cursize );
		MSG_WriteBigString( &message, text );
		fprintf( trace, "%d\t", message.cursize );
		MSG_WriteData( &message, text, strlen( text ) + 1 );
		MSG_BeginReading( &message );
		fprintf( trace, "%d\t%d\t%d\n", (int)strlen( MSG_ReadString( &message ) ),
			(int)strlen( MSG_ReadBigString( &message ) ), (int)strlen( MSG_ReadString( &message ) ) );
	} else if ( !strcmp( field[0], "readtext" ) ) {
		/* Each way of reading the same bytes. */
		StartMessage( &message, 1 );
		message.cursize = ReadHexadecimal( field[1], messageData );
		MSG_BeginReadingOOB( &message );
		WriteRow( "text", MSG_ReadString( &message ) );
		MSG_BeginReadingOOB( &message );
		WriteRow( "bigtext", MSG_ReadBigString( &message ) );
		MSG_BeginReadingOOB( &message );
		WriteRow( "line", MSG_ReadStringLine( &message ) );
		WriteRow( "line", MSG_ReadStringLine( &message ) );
	} else if ( !strcmp( field[0], "compress" ) ) {
		StartMessage( &message, 1 );
		message.cursize = ReadHexadecimal( field[1], messageData );
		Huff_Compress( &message, 0 );
		WriteMessage( &message );
		Huff_Decompress( &message, 0 );
		WriteMessage( &message );
	} else if ( !strcmp( field[0], "compresspattern" ) ) {
		StartMessage( &message, 1 );
		message.cursize = atoi( field[1] );
		FillPattern( messageData, message.cursize, atoi( field[2] ) );
		Huff_Compress( &message, 0 );
		fprintf( trace, "compressed\t%d\t%08x\n", message.cursize, Checksum( messageData, message.cursize ) );
	} else if ( !strcmp( field[0], "hashkey" ) ) {
		fprintf( trace, "hash\t%d\n", Com_HashKey( field[1], atoi( field[2] ) ) );
	} else {
		return 0;
	}
	return 1;
}

static void ReadWords( const char *text, unsigned *words ) {
	memset( words, 0, STATE_WORDS * 4 );
	for ( ; *text; text += strcspn( text, " " ), text += *text == ' ' ) {
		words[atoi( text )] = strtoul( strchr( text, '=' ) + 1, NULL, 16 );
	}
}

static void WriteWords( const unsigned *words, int count, const msg_t *message ) {
	int index;

	fputs( "read\t", trace );
	for ( index = 0; index < count; index++ ) {
		if ( words[index] ) {
			fprintf( trace, "%d=%x ", index, words[index] );
		}
	}
	fprintf( trace, "\t%d\n", message->bit );
}

/* entity <is forced> <is removed> <from> <to>: written, then read back. */
static void RunEntityStep( char **field ) {
	unsigned from[STATE_WORDS], to[STATE_WORDS], made[STATE_WORDS];
	msg_t message;

	ReadWords( field[3], from );
	ReadWords( field[4], to );
	StartMessage( &message, 0 );
	MSG_WriteDeltaEntity( &message, (entityState_t *)from, atoi( field[2] ) ? NULL : (entityState_t *)to, atoi( field[1] ) );
	WriteMessage( &message );
	if ( message.cursize ) {
		memset( made, 0, sizeof( made ) );
		MSG_BeginReading( &message );
		MSG_ReadDeltaEntity( &message, (entityState_t *)from, (entityState_t *)made,
			MSG_ReadBits( &message, GENTITYNUM_BITS ) );
		WriteWords( made, sizeof( entityState_t ) / 4, &message );
	}
}

/* player <from> <to>: written, then read back. */
static void RunPlayerStep( char **field ) {
	unsigned from[STATE_WORDS], to[STATE_WORDS], made[STATE_WORDS];
	msg_t message;

	ReadWords( field[1], from );
	ReadWords( field[2], to );
	StartMessage( &message, 0 );
	MSG_WriteDeltaPlayerstate( &message, (playerState_t *)from, (playerState_t *)to );
	WriteMessage( &message );
	memset( made, 0, sizeof( made ) );
	MSG_BeginReading( &message );
	MSG_ReadDeltaPlayerstate( &message, (playerState_t *)from, (playerState_t *)made );
	WriteWords( made, sizeof( playerState_t ) / 4, &message );
}

/* Time, angles, buttons, weapon and the three movements. */
static void ReadUserCommand( const char *text, usercmd_t *command ) {
	int forward, right, up, weapon;

	memset( command, 0, sizeof( *command ) );
	sscanf( text, "%d %d %d %d %d %d %d %d %d", &command->serverTime, &command->angles[0], &command->angles[1],
		&command->angles[2], &command->buttons, &weapon, &forward, &right, &up );
	command->weapon = weapon;
	command->forwardmove = forward;
	command->rightmove = right;
	command->upmove = up;
}

/* usercommand <key> <from> <to>: written, then read back. */
static void RunUserCommandStep( char **field ) {
	usercmd_t from, to, made;
	msg_t message;
	int key = strtoll( field[1], NULL, 10 );

	ReadUserCommand( field[2], &from );
	ReadUserCommand( field[3], &to );
	StartMessage( &message, 0 );
	MSG_WriteDeltaUsercmdKey( &message, key, &from, &to );
	WriteMessage( &message );
	MSG_BeginReading( &message );
	MSG_ReadDeltaUsercmdKey( &message, key, &from, &made );
	fprintf( trace, "read\t%d %d %d %d %d %d %d %d %d\t%d\n", made.serverTime, made.angles[0], made.angles[1],
		made.angles[2], made.buttons, made.weapon, made.forwardmove, made.rightmove, made.upmove, message.bit );
}

/* Channel 0 and 2 are a client's, 1 and 3 a server's. */
static int RunChannelStep( char **field ) {
	netchan_t *channel = &channels[atoi( field[1] ) % MAX_CHANNELS];
	datagram_t *datagram;
	msg_t message;

	if ( !strcmp( field[0], "channel" ) ) {
		netadr_t address = NetworkAddress( atoi( field[1] ) & 1 );

		StartPort( atoi( field[2] ) );
		Netchan_Setup( atoi( field[1] ) & 1 ? NS_SERVER : NS_CLIENT, channel, address, atoi( field[2] ) );
	} else if ( !strcmp( field[0], "sequences" ) ) {
		channel->outgoingSequence = strtoll( field[2], NULL, 10 );
		channel->incomingSequence = strtoll( field[3], NULL, 10 );
	} else if ( !strcmp( field[0], "send" ) ) {
		static byte body[MAX_MSGLEN * 2];

		FillPattern( body, atoi( field[2] ), atoi( field[3] ) );
		Netchan_Transmit( channel, atoi( field[2] ), body );
		WriteDatagrams();
		fprintf( trace, "unsent\t%d\t%d\n", channel->unsentFragments, channel->outgoingSequence );
	} else if ( !strcmp( field[0], "sendmore" ) ) {
		Netchan_TransmitNextFragment( channel );
		WriteDatagrams();
		fprintf( trace, "unsent\t%d\t%d\n", channel->unsentFragments, channel->outgoingSequence );
	} else if ( !strcmp( field[0], "receive" ) ) {
		datagram = &datagrams[atoi( field[2] )];
		StartMessage( &message, 0 );
		message.cursize = datagram->length - atoi( field[3] );
		memcpy( messageData, datagram->data, message.cursize );
		if ( Netchan_Process( channel, &message ) ) {
			FlushPrints();
			fprintf( trace, "received\t%d\t%08x\t%d\t%d\n", message.cursize - message.readcount,
				Checksum( messageData + message.readcount, message.cursize - message.readcount ),
				channel->incomingSequence, channel->dropped );
		} else {
			WriteRow( "received", "nothing" );
		}
	} else {
		return 0;
	}
	return 1;
}

/*
demo <file>: the game state a recording starts with, read in the order of CL_ParseGamestate (cl_parse.c). The trace
has sizes and checksums and none of the game's own text.
*/
static void RunDemoStep( const char *path ) {
	static entityState_t nothing, made;
	byte *file;
	msg_t message;
	int command, index, size;
	char *text;

	if ( FS_ReadFile( path, (void **)&file ) < 8 ) {
		Com_Error( ERR_DROP, "no recording %s", path );
	}
	StartMessage( &message, 0 );
	memcpy( &size, file + 4, 4 );
	memcpy( &index, file, 4 );
	message.cursize = size;
	memcpy( messageData, file + 8, size );
	FS_FreeFile( file );
	MSG_BeginReading( &message );
	fprintf( trace, "message\t%d\t%d\t%d\n", index, size, MSG_ReadLong( &message ) );
	fprintf( trace, "start\t%d", MSG_ReadByte( &message ) );
	fprintf( trace, "\t%d\n", MSG_ReadLong( &message ) );
	while ( ( command = MSG_ReadByte( &message ) ) != svc_EOF ) {
		if ( command == svc_configstring ) {
			index = MSG_ReadShort( &message );
			text = MSG_ReadBigString( &message );
			fprintf( trace, "configstring\t%d\t%d\t%08x\n", index, (int)strlen( text ), Checksum( (byte *)text, strlen( text ) ) );
		} else if ( command == svc_baseline ) {
			memset( &made, 0, sizeof( made ) );
			MSG_ReadDeltaEntity( &message, &nothing, &made, MSG_ReadBits( &message, GENTITYNUM_BITS ) );
			fprintf( trace, "baseline\t%d\t%08x\n", made.number, Checksum( (byte *)&made, sizeof( made ) ) );
		} else {
			Com_Error( ERR_DROP, "bad command %d", command );
		}
	}
	fprintf( trace, "client\t%d", MSG_ReadLong( &message ) );
	fprintf( trace, "\t%d", MSG_ReadLong( &message ) );
	fprintf( trace, "\t%d\t%d\n", MSG_ReadByte( &message ), message.bit );
}

int RunNetworkStep( int count, char **field ) {
	/* As CL_Init does: reading a state looks at it. */
	cl_shownet = Cvar_Get( "cl_shownet", "0", CVAR_TEMP );
	if ( !strcmp( field[0], "entity" ) ) {
		RunEntityStep( field );
	} else if ( !strcmp( field[0], "player" ) ) {
		RunPlayerStep( field );
	} else if ( !strcmp( field[0], "usercommand" ) ) {
		RunUserCommandStep( field );
	} else if ( !strcmp( field[0], "demo" ) ) {
		RunDemoStep( field[1] );
	} else {
		return RunChannelStep( field ) || RunConnectionStep( count, field ) || RunTextMessageStep( field )
			|| RunBitStep( field );
	}
	return 1;
}
