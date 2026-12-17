/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the id capture program.

    idcapture math <output>            the q_math.c trace
    idcapture script <input> <output>  replays a capture script through id's code

A script has one step per line: a verb and its tab-separated fields. The trace repeats each step
after "> " and follows it with what id's code did, so a trace is also the script a Swift test replays.
*/
#include "capture.h"

FILE *trace;
int muted;

static char prints[1 << 20];
static int printLength;
static char fileBody[MAX_FIELDS][40000];
static char fileName[MAX_FIELDS][MAX_QPATH];
static int fileCount;

extern jmp_buf abortframe;
extern qboolean com_errorEntered;

void WriteEscaped( const char *text ) {
	const unsigned char *byte;

	for ( byte = (const unsigned char *)text; *byte; byte++ ) {
		if ( *byte == '\\' ) {
			fputs( "\\\\", trace );
		} else if ( *byte < 0x20 || *byte > 0x7e ) {
			fprintf( trace, "\\x%02x", *byte );
		} else {
			fputc( *byte, trace );
		}
	}
}

void FlushPrints( void ) {
	if ( printLength ) {
		prints[printLength] = 0;
		printLength = 0;
		fputs( "print\t", trace );
		WriteEscaped( prints );
		fputc( '\n', trace );
	}
}

void WriteRow( const char *label, const char *text ) {
	FlushPrints();
	fprintf( trace, "%s\t", label );
	WriteEscaped( text );
	fputc( '\n', trace );
}

/* Turns \\ and \xNN back into bytes, in place. */
static void Unescape( char *text ) {
	char *out = text, digits[3] = { 0, 0, 0 };

	while ( *text ) {
		if ( text[0] == '\\' && text[1] == 'x' ) {
			digits[0] = text[2];
			digits[1] = text[3];
			*out++ = (char)strtol( digits, NULL, 16 );
			text += 4;
		} else {
			if ( text[0] == '\\' ) {
				text++;
			}
			*out++ = *text++;
		}
	}
	*out = 0;
}

/* What id's code asks of the platform and of the engine parts that are not linked. */

void Sys_Print( const char *text ) {
	int length = strlen( text );

	if ( !muted && printLength + length < (int)sizeof( prints ) - 1 ) {
		memcpy( prints + printLength, text, length );
		printLength += length;
	}
}

void Sys_Error( const char *format, ... ) {
	char message[4096];
	va_list arguments;

	va_start( arguments, format );
	vsnprintf( message, sizeof( message ), format, arguments );
	va_end( arguments );
	WriteRow( "fatal", message );
	com_errorEntered = qfalse;
	longjmp( abortframe, 1 );
}

#if !defined( SQ3_NETWORK ) && !defined( SQ3_CLIENT )
void CL_ForwardCommandToServer( const char *text ) {
	WriteRow( "forward", text );
}
#endif

/* id's Linux builds take these two from assembly files. */
void Com_Memcpy( void *destination, const void *source, const size_t count ) { memcpy( destination, source, count ); }
void Com_Memset( void *destination, const int value, const size_t count ) { memset( destination, value, count ); }

#ifndef SQ3_SERVER
void SV_Shutdown( char *message ) {}
#endif
#ifndef SQ3_CLIENT
void CL_Shutdown( void ) {}
void CL_Disconnect( qboolean showMainMenu ) {}
void CL_FlushMemory( void ) {}
void CL_ConsolePrint( char *text ) {}
void SCR_UpdateScreen( void ) {}
#endif

#ifndef SQ3_FILE_SYSTEM
/* The first capture program has no file system: these stand in for files.c. */
void FS_PureServerSetLoadedPaks( const char *sums, const char *names ) {}
int RunFileStep( int count, char **field ) { return 0; }

/* "exec" reads files that a script defined with the "file" verb. */
int FS_ReadFile( const char *path, void **buffer ) {
	int index;

	*buffer = NULL;
	for ( index = 0; index < fileCount; index++ ) {
		if ( !strcmp( fileName[index], path ) ) {
			*buffer = fileBody[index];
			return strlen( fileBody[index] );
		}
	}
	return -1;
}

void FS_FreeFile( void *buffer ) {}

/* Files written by id's code go to the trace, one row for each FS_Printf. */
fileHandle_t FS_FOpenFileWrite( const char *path ) {
	WriteRow( "open", path );
	return 1;
}

void FS_FCloseFile( fileHandle_t file ) {}

void QDECL FS_Printf( fileHandle_t file, const char *format, ... ) {
	char line[40000];
	va_list arguments;

	va_start( arguments, format );
	vsnprintf( line, sizeof( line ), format, arguments );
	va_end( arguments );
	WriteRow( "write", line );
}
#endif

#ifndef SQ3_ASSETS
/* Only the third capture program has id's decoders. */
int RunAssetStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_COLLISION
/* Only the fourth capture program has id's collision code. */
int RunCollisionStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_NETWORK
/* Only the sixth capture program has id's messages, client and server. */
int RunNetworkStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_SERVER
/* Only the eighth capture program has id's whole server. */
int RunServerStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_WORLD
/* Only the seventh capture program has the entities of id's server. */
int RunWorldStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_MOVEMENT
/* Only the eighth capture program has the game's movement code. */
int RunMovementStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_VIRTUAL_MACHINE
/* Only the fifth capture program has id's virtual machine. */
int RunVirtualMachineStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_CLIENT
/* Only the client capture program has id's client. */
int RunGameClientStep( int count, char **field ) { return 0; }
#endif

#ifndef SQ3_BOTS
/* Only the bot capture program has id's bot library. */
int RunBotStep( int count, char **field ) { return 0; }
#endif

static void RunStep( char *line ) {
	char *field[MAX_FIELDS], *cursor = line;
	int count = 0, index;

	fprintf( trace, "> %s\n", line );
	while ( cursor && count < MAX_FIELDS ) {
		field[count++] = cursor;
		cursor = strchr( cursor, '\t' );
		if ( cursor ) {
			*cursor++ = 0;
		}
	}
	for ( index = 1; index < count; index++ ) {
		Unescape( field[index] );
	}
	for ( index = count; index < MAX_FIELDS; index++ ) {
		field[index] = "";
	}

	if ( !strcmp( field[0], "file" ) ) {
		Q_strncpyz( fileName[fileCount], field[1], MAX_QPATH );
		Q_strncpyz( fileBody[fileCount], field[2], sizeof( fileBody[0] ) );
		fileCount++;
	} else if ( !setjmp( abortframe ) ) {
		if ( !RunConsoleStep( count, field ) && !RunKeyStep( count, field )
			&& !RunTextStep( count, field ) && !RunHostStep( count, field ) && !RunFileStep( count, field )
			&& !RunAssetStep( count, field ) && !RunCollisionStep( count, field )
			&& !RunVirtualMachineStep( count, field ) && !RunNetworkStep( count, field )
			&& !RunWorldStep( count, field ) && !RunServerStep( count, field )
			&& !RunMovementStep( count, field ) && !RunGameClientStep( count, field )
			&& !RunBotStep( count, field ) ) {
			fprintf( stderr, "idcapture: unknown verb %s\n", field[0] );
			exit( 1 );
		}
	}
	FlushPrints();
}

static void RunScript( const char *path ) {
	static char line[1000000];
	FILE *input = fopen( path, "rb" );

	if ( !input ) {
		fprintf( stderr, "idcapture: cannot read %s\n", path );
		exit( 1 );
	}
	/* The order of Com_Init. */
	Com_InitSmallZoneMemory();
	Cvar_Init();
	Cbuf_Init();
#if defined( SQ3_ASSETS ) || defined( SQ3_COLLISION ) || defined( SQ3_SERVER ) || defined( SQ3_CLIENT )
	/* Room for the music, which the game reads a piece at a time and the captures read whole, and for maps. */
	Cvar_Get( "com_zoneMegs", "64", CVAR_LATCH | CVAR_ARCHIVE );
#endif
	Com_InitZoneMemory();
	Cmd_Init();
	CL_InitKeyCommands();
	while ( fgets( line, sizeof( line ), input ) ) {
		line[strcspn( line, "\n" )] = 0;
		if ( line[0] && line[0] != '#' ) {
			RunStep( line );
		}
	}
	fclose( input );
}

int main( int argc, char **argv ) {
	trace = fopen( argv[argc - 1], "wb" );
	if ( argc < 3 || !trace ) {
		fprintf( stderr, "usage: idcapture math <output> | script <input> <output>\n" );
		return 1;
	}
	if ( !strcmp( argv[1], "math" ) ) {
		WriteMathTrace();
	} else {
		RunScript( argv[2] );
	}
	fclose( trace );
	return 0;
}
