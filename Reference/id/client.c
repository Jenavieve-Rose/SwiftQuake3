/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's client (cl_main.c, cl_parse.c, cl_input.c, cl_cgame.c,
cl_ui.c, cl_console.c, cl_scrn.c), running the retail cgame and user interface in id's interpreter. The renderer and
the sound system are the recording ones of client_renderer.c and client_sound.c, which write every call they get as a
`call` row. The server is not linked: a client plays demos here, or is put straight into a game (`fakeconnect`) so that
its commands and packets can be seen.

    clientinit                 CL_Init and CL_StartHunkUsers, as Com_Init calls them
    sounddirector              hands every sound call to id's own rules as well, and writes their channels as
                               `director` rows (client_director.c)
    soundclock <msec>          sets the client's time (cls.realtime), which the director reads as its clock
    soundcall <call> <fields>  makes one sound call, written as the recording sound system writes it: start (none or
                               an origin, entity, channel, sound), startlocal, register, beginregistration,
                               respatialize, entityposition, addloop, addrealloop, stoploop, clearloops, update,
                               stopall, clearbuffer or disable; vectors as the bits of their floats
    clientcommand <text>       adds text to the command buffer
    clientframe <msec> [count] Cbuf_Execute and CL_Frame, as Com_Frame calls them, count times
    clientkey <key> <down> <time>  a key event (CL_KeyEvent)
    clientmouse <dx> <dy> <time>  a mouse event (CL_MouseEvent)
    clientjoystick <axis> <value> <time>  a joystick event (CL_JoystickEvent)
    fakeconnect <feed> <message> <command> <serverId> <serverTime> [remote]  an active connection with no server and
                               no cgame, whose last snapshot is that message at that time: over the loopback, or
                               with `remote` to an internet address
    clientcmdvalue <weapon> <sensitivity>  what the cgame tells the client each frame (CL_SetUserCmdValue)
    clientsend <msec> [count]  Cbuf_Execute and the part of CL_Frame that makes and sends commands (CL_SendCmd), with
                               the server's time and the frame's event time (com_frameTime) moved on as far as the
                               client's, count times

After each frame it writes a `frame` row, a `snapshot` row for each slot of the snapshot buffer that changed, a
`usercmd` row for each new command and a `packet` row for each packet the client sent.
*/
#include "capture.h"
#include "qcommon/vm_local.h"
#include "game/botlib.h"

extern void CL_KeyEvent( int key, qboolean down, unsigned time );
extern void CL_MouseEvent( int dx, int dy, int time );
extern void CL_JoystickEvent( int axis, int value, int time );
extern void CL_SendCmd( void );
extern void CL_SetUserCmdValue( int userCmdValue, float sensitivityScale );
extern void StartDirector( void );

/* Reads three fields of float bits as a vector. */
static void ReadVector( char **field, vec3_t vector ) {
	unsigned word;
	int index;

	for ( index = 0; index < 3; index++ ) {
		word = (unsigned)strtoul( field[index], NULL, 16 );
		memcpy( &vector[index], &word, sizeof( word ) );
	}
}

/* Makes one sound call of a `soundcall` step, through the recording sound system (client_sound.c). */
static void SoundCall( int count, char **field ) {
	vec3_t origin, velocity, axis[3];
	const char *call = field[1];

	if ( !strcmp( call, "start" ) ) {
		if ( !strcmp( field[2], "none" ) ) {
			S_StartSound( NULL, atoi( field[3] ), atoi( field[4] ), atoi( field[5] ) );
		} else {
			ReadVector( field + 2, origin );
			S_StartSound( origin, atoi( field[5] ), atoi( field[6] ), atoi( field[7] ) );
		}
	} else if ( !strcmp( call, "startlocal" ) ) {
		S_StartLocalSound( atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( call, "register" ) ) {
		S_RegisterSound( field[2], qfalse );
	} else if ( !strcmp( call, "beginregistration" ) ) {
		S_BeginRegistration();
	} else if ( !strcmp( call, "respatialize" ) ) {
		ReadVector( field + 3, origin );
		ReadVector( field + 6, axis[0] );
		ReadVector( field + 9, axis[1] );
		ReadVector( field + 12, axis[2] );
		S_Respatialize( atoi( field[2] ), origin, axis, 0 );
	} else if ( !strcmp( call, "entityposition" ) ) {
		ReadVector( field + 3, origin );
		S_UpdateEntityPosition( atoi( field[2] ), origin );
	} else if ( !strcmp( call, "addloop" ) || !strcmp( call, "addrealloop" ) ) {
		ReadVector( field + 3, origin );
		ReadVector( field + 6, velocity );
		if ( !strcmp( call, "addloop" ) ) {
			S_AddLoopingSound( atoi( field[2] ), origin, velocity, atoi( field[9] ) );
		} else {
			S_AddRealLoopingSound( atoi( field[2] ), origin, velocity, atoi( field[9] ) );
		}
	} else if ( !strcmp( call, "stoploop" ) ) {
		S_StopLoopingSound( atoi( field[2] ) );
	} else if ( !strcmp( call, "clearloops" ) ) {
		S_ClearLoopingSounds( atoi( field[2] ) );
	} else if ( !strcmp( call, "update" ) ) {
		S_Update();
		cls.framecount++;
	} else if ( !strcmp( call, "stopall" ) ) {
		S_StopAllSounds();
	} else if ( !strcmp( call, "clearbuffer" ) ) {
		S_ClearSoundBuffer();
	} else if ( !strcmp( call, "disable" ) ) {
		S_DisableSounds();
	} else {
		Com_Error( ERR_FATAL, "soundcall: unknown call %s", call );
	}
}

static char callLine[1 << 16];
static int callLength;
static unsigned snapshotSums[PACKET_BACKUP];
static int lastCommand;

/* The files under test allocate here (idcapture.py): id's own hunk keeps addresses in an int. */
void *Sq3_HunkAlloc( int size, ha_pref preference ) {
	return calloc( 1, size );
}

/* A float to an int as x86 does it: what doesn't fit becomes the lowest number. */
int Sq3_Truncate( float value ) {
	return value >= -2147483648.0f && value < 2147483648.0f ? (int)value : (int)0x80000000;
}

/* What the modules learn of the hunk (CG_MEMORY_REMAINING, UI_MEMORY_REMAINING): the port has no hunk, and answers
   the room id's default 56 MB hunk has after a map is loaded, as this does. */
int Sq3_MemoryRemaining( void ) {
	return 32 * 1024 * 1024;
}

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

/* Adds text to the call being written. */
void WriteCall( const char *format, ... ) {
	va_list arguments;

	va_start( arguments, format );
	callLength += vsnprintf( callLine + callLength, sizeof( callLine ) - callLength, format, arguments );
	va_end( arguments );
}

/* Adds words to the call being written, each as eight hexadecimal digits: floats as their bits. */
void WriteCallWords( const void *data, int size ) {
	const unsigned *word = data;
	int index;

	for ( index = 0; index < size / 4; index++ ) {
		WriteCall( "\t%08x", word[index] );
	}
}

/* Writes the call as a row. */
void EndCall( void ) {
	FlushPrints();
	fputs( "call\t", trace );
	WriteEscaped( callLine );
	fputc( '\n', trace );
	callLength = 0;
	callLine[0] = 0;
}

/* Nothing comes from the system: no window, no keyboard, and a clock that stands still (host.c). */
sysEvent_t Sys_GetEvent( void ) {
	sysEvent_t event;

	memset( &event, 0, sizeof( event ) );
	return event;
}

qboolean Sys_StringToAdr( const char *text, netadr_t *address ) { return qfalse; }
/* A connection made by `fakeconnect remote` is to the internet, where id counts packets (CL_ReadyToSendPacket). */
qboolean Sys_IsLANAddress( netadr_t address ) { return address.type != NA_IP; }

/* What goes to the internet is written as it is sent. */
void Sys_SendPacket( int length, const void *data, netadr_t to ) {
	FlushPrints();
	fprintf( trace, "packet\t%d\t%08x\n", length, Checksum( data, length ) );
}
qboolean Sys_LowPhysicalMemory( void ) { return qtrue; }
void Sys_BeginProfiling( void ) {}

/* Cinematics come in a later phase: none plays here. */
int CIN_PlayCinematic( const char *name, int x, int y, int w, int h, int flags ) { return -1; }
e_status CIN_StopCinematic( int handle ) { return FMV_EOF; }
e_status CIN_RunCinematic( int handle ) { return FMV_EOF; }
void CIN_DrawCinematic( int handle ) {}
void CIN_SetExtents( int handle, int x, int y, int w, int h ) {}
void CIN_UploadCinematic( int handle ) {}
void CIN_CloseAllVideos( void ) {}
void SCR_RunCinematic( void ) {}
void SCR_StopCinematic( void ) {}
void SCR_DrawCinematic( void ) {}
void CL_PlayCinematic_f( void ) {}

/* The bot library parses Team Arena's menus for the modules; the retail base game never asks. */
botlib_export_t *botlib_export;

/* The server isn't linked. */
void SV_Frame( int msec ) {}
void SV_PacketEvent( netadr_t from, msg_t *message ) {}
void SV_ShutdownGameProgs( void ) {}

static void WriteFrame( void ) {
	FlushPrints();
	fprintf( trace, "frame\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n", cls.state, cls.realtime, cl.serverTime,
		cl.snap.messageNum, cl.snap.serverTime, clc.serverCommandSequence, clc.timeDemoFrames, cls.keyCatchers );
}

/* A row for each slot of the snapshot buffer that changed since the last step; none when `isWritten` is 0. */
static void WriteSnapshots( int isWritten ) {
	clSnapshot_t *snapshot;
	unsigned sum, entities;
	int index, entity;

	FlushPrints();
	for ( index = 0; index < PACKET_BACKUP; index++ ) {
		snapshot = &cl.snapshots[index];
		entities = 0;
		if ( snapshot->valid && cl.parseEntitiesNum - snapshot->parseEntitiesNum < MAX_PARSE_ENTITIES ) {
			for ( entity = 0; entity < snapshot->numEntities; entity++ ) {
				entities ^= Checksum( &cl.parseEntities[( snapshot->parseEntitiesNum + entity ) & ( MAX_PARSE_ENTITIES - 1 )],
					sizeof( entityState_t ) ) + entity;
			}
		}
		sum = Checksum( snapshot, sizeof( *snapshot ) ) ^ entities;
		if ( sum == snapshotSums[index] ) {
			continue;
		}
		snapshotSums[index] = sum;
		if ( !isWritten ) {
			continue;
		}
		fprintf( trace, "snapshot\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%08x\t%08x\t%08x\n", index, snapshot->valid,
			snapshot->snapFlags, snapshot->serverTime, snapshot->messageNum, snapshot->deltaNum, snapshot->ping,
			snapshot->serverCommandNum, snapshot->numEntities, snapshot->parseEntitiesNum,
			Checksum( snapshot->areamask, sizeof( snapshot->areamask ) ), Checksum( &snapshot->ps, sizeof( playerState_t ) ),
			entities );
	}
}

/* A row for each command made since the last step, and for each packet sent. */
static void WriteCommandsAndPackets( void ) {
	static byte data[MAX_MSGLEN];
	usercmd_t *command;
	netadr_t from;
	msg_t message;

	FlushPrints();
	if ( cl.cmdNumber < lastCommand ) {
		lastCommand = cl.cmdNumber;
	}
	for ( ; lastCommand < cl.cmdNumber; lastCommand++ ) {
		command = &cl.cmds[( lastCommand + 1 ) & CMD_MASK];
		fprintf( trace, "usercmd\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n", lastCommand + 1, command->serverTime,
			command->angles[0], command->angles[1], command->angles[2], command->buttons, command->weapon,
			command->forwardmove, command->rightmove, command->upmove );
	}
	MSG_Init( &message, data, sizeof( data ) );
	while ( NET_GetLoopPacket( NS_SERVER, &from, &message ) ) {
		fprintf( trace, "packet\t%d\t%08x\n", message.cursize, Checksum( data, message.cursize ) );
		MSG_Init( &message, data, sizeof( data ) );
	}
}

static void FakeConnect( char **field ) {
	netadr_t address;

	memset( &address, 0, sizeof( address ) );
	address.type = NA_LOOPBACK;
	if ( field[6] && !strcmp( field[6], "remote" ) ) {
		address.type = NA_IP;
		address.ip[0] = 192;
		address.ip[1] = 0;
		address.ip[2] = 2;
		address.ip[3] = 1;
		address.port = BigShort( PORT_SERVER );
	}
	clc.serverAddress = address;
	Netchan_Setup( NS_CLIENT, &clc.netchan, address, Cvar_VariableValue( "net_qport" ) );
	clc.checksumFeed = atoi( field[1] );
	clc.serverMessageSequence = atoi( field[2] );
	clc.serverCommandSequence = atoi( field[3] );
	cl.serverId = atoi( field[4] );
	cl.serverTime = cl.snap.serverTime = atoi( field[5] );
	cl.snap.messageNum = clc.serverMessageSequence;
	cl.snap.valid = qtrue;
	cls.state = CA_ACTIVE;
	Q_strncpyz( cls.servername, "localhost", sizeof( cls.servername ) );
	lastCommand = cl.cmdNumber;
}

int RunGameClientStep( int count, char **field ) {
	int index, repeat;

	if ( !strcmp( field[0], "clientinit" ) ) {
		RegisterHostVariables();
		Cvar_Get( "vm_cgame", "1", CVAR_ARCHIVE );
		Cvar_Get( "vm_ui", "1", CVAR_ARCHIVE );
		Cvar_Get( "net_qport", "1999", CVAR_INIT );
		com_developer = Cvar_Get( "developer", "0", CVAR_TEMP );
		/* What CL_Frame reads of Com_Init's own (common.c). */
		cl_paused = Cvar_Get( "cl_paused", "0", CVAR_ROM );
		sv_paused = Cvar_Get( "sv_paused", "0", CVAR_ROM );
		Netchan_Init( 1999 );
		CL_Init();
		CL_StartHunkUsers();
		WriteSnapshots( 0 );
	} else if ( !strcmp( field[0], "sounddirector" ) ) {
		StartDirector();
	} else if ( !strcmp( field[0], "soundclock" ) ) {
		cls.realtime = atoi( field[1] );
	} else if ( !strcmp( field[0], "soundcall" ) ) {
		SoundCall( count, field );
	} else if ( !strcmp( field[0], "clientcommand" ) ) {
		Cbuf_AddText( field[1] );
		Cbuf_AddText( "\n" );
	} else if ( !strcmp( field[0], "clientframe" ) ) {
		repeat = count > 2 ? atoi( field[2] ) : 1;
		for ( index = 0; index < repeat; index++ ) {
			Cbuf_Execute();
			CL_Frame( atoi( field[1] ) );
			WriteFrame();
			WriteSnapshots( 1 );
			WriteCommandsAndPackets();
		}
	} else if ( !strcmp( field[0], "clientsend" ) ) {
		repeat = count > 2 ? atoi( field[2] ) : 1;
		for ( index = 0; index < repeat; index++ ) {
			Cbuf_Execute();
			cls.realFrametime = cls.frametime = atoi( field[1] );
			cls.realtime += cls.frametime;
			cl.serverTime += cls.frametime;
			com_frameTime = cls.realtime;
			CL_SendCmd();
			WriteFrame();
			WriteCommandsAndPackets();
		}
	} else if ( !strcmp( field[0], "clientkey" ) ) {
		CL_KeyEvent( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "clientmouse" ) ) {
		CL_MouseEvent( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "clientjoystick" ) ) {
		CL_JoystickEvent( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "clientcmdvalue" ) ) {
		CL_SetUserCmdValue( atoi( field[1] ), atof( field[2] ) );
	} else if ( !strcmp( field[0], "fakeconnect" ) ) {
		FakeConnect( field );
	} else {
		return 0;
	}
	return 1;
}
