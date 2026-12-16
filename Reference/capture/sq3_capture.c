/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the injected clock, the injected random seed and the capture
commands of the ioquake3 reference build. Each capture command writes one tab-separated trace
that a Swift test reproduces. Nothing in this file is part of the Swift port.
*/
#include "q_shared.h"
#include "qcommon.h"
#include "sq3_capture.h"

#include <stdio.h>
#include <stdlib.h>

static int sq3_environmentRead;
static int sq3_seedInjected;
static unsigned int sq3_seed;
static int sq3_clockStep;
static int sq3_clockNow;

static void SQ3_ReadEnvironment( void ) {
	const char *seed, *step;

	if ( sq3_environmentRead ) {
		return;
	}
	sq3_environmentRead = 1;

	seed = getenv( "SQ3_SEED" );
	if ( seed && *seed ) {
		sq3_seedInjected = 1;
		sq3_seed = (unsigned int)strtoul( seed, NULL, 10 );
	}

	step = getenv( "SQ3_CLOCK_STEP_MSEC" );
	if ( step && *step ) {
		sq3_clockStep = atoi( step );
	}
}

int SQ3_SeedIsInjected( void ) {
	SQ3_ReadEnvironment();
	return sq3_seedInjected;
}

int SQ3_SeedRandom( void ) {
	if ( !SQ3_SeedIsInjected() ) {
		return 0;
	}
	srand( sq3_seed );
	return 1;
}

int SQ3_Milliseconds( int *milliseconds ) {
	SQ3_ReadEnvironment();
	if ( sq3_clockStep <= 0 ) {
		return 0;
	}
	*milliseconds = sq3_clockNow;
	sq3_clockNow += sq3_clockStep;
	return 1;
}

/* Reads a whole file through stdio: capture inputs live outside the game's search path. */
static char *SQ3_ReadInput( const char *path, long *length ) {
	FILE *file;
	char *contents;

	file = fopen( path, "rb" );
	if ( !file ) {
		Com_Error( ERR_FATAL, "sq3: cannot read %s", path );
	}
	fseek( file, 0, SEEK_END );
	*length = ftell( file );
	fseek( file, 0, SEEK_SET );
	contents = malloc( *length + 1 );
	if ( !contents || fread( contents, 1, *length, file ) != (size_t)*length ) {
		Com_Error( ERR_FATAL, "sq3: short read of %s", path );
	}
	contents[*length] = 0;
	fclose( file );
	return contents;
}

static FILE *SQ3_OpenTrace( const char *path ) {
	FILE *trace = fopen( path, "wb" );
	if ( !trace ) {
		Com_Error( ERR_FATAL, "sq3: cannot write %s", path );
	}
	return trace;
}

/* Writes text with a backslash as \\ and every byte outside printable ASCII as \xNN, so a
   field never holds a tab or a line break. */
static void SQ3_WriteEscaped( FILE *trace, const char *text ) {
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

/*
sq3_identity <output>

What the reference is: its version, the protocols it speaks, and proof that the injected seed and
clock are in force (the first three values of the seeded generator, two clock intervals).
*/
static void SQ3_Identity_f( void ) {
	FILE *trace;
	int first, second, third;

	if ( Cmd_Argc() != 2 ) {
		Com_Error( ERR_FATAL, "usage: sq3_identity <output file>" );
	}
	trace = SQ3_OpenTrace( Cmd_Argv( 1 ) );

	fprintf( trace, "version\t%s\n", Q3_VERSION );
	fprintf( trace, "architecture\t%s\n", ARCH_STRING );
	fprintf( trace, "protocol\t%s\n", Cvar_VariableString( "protocol" ) );
	fprintf( trace, "com_protocol\t%s\n", Cvar_VariableString( "com_protocol" ) );
	fprintf( trace, "com_legacyprotocol\t%s\n", Cvar_VariableString( "com_legacyprotocol" ) );

	fprintf( trace, "seed injected\t%d\n", SQ3_SeedIsInjected() );
	if ( SQ3_SeedRandom() ) {
		first = rand();
		second = rand();
		third = rand();
		fprintf( trace, "seeded rand\t%d\t%d\t%d\n", first, second, third );
	}

	first = Sys_Milliseconds();
	second = Sys_Milliseconds();
	third = Sys_Milliseconds();
	fprintf( trace, "clock step injected\t%d\n", sq3_clockStep );
	if ( sq3_clockStep > 0 ) {
		fprintf( trace, "clock intervals\t%d\t%d\n", second - first, third - second );
	}
	fclose( trace );
}

/* One trace row for the line just tokenized: its number, Cmd_Argc(), Cmd_Args(), each Cmd_Argv(). */
static void SQ3_WriteTokenRow( FILE *trace, int lineNumber ) {
	int argument;

	fprintf( trace, "%d\t%d\t", lineNumber, Cmd_Argc() );
	SQ3_WriteEscaped( trace, Cmd_Args() );
	for ( argument = 0; argument < Cmd_Argc(); argument++ ) {
		fputc( '\t', trace );
		SQ3_WriteEscaped( trace, Cmd_Argv( argument ) );
	}
	fputc( '\n', trace );
}

/*
sq3_tokens <input> <output>

Runs Cmd_TokenizeString (cmd.c) over every line of the input and writes, per line, the argument
count, Cmd_Args() and each argument. With quotes honoured, this function is unchanged from id's.
*/
static void SQ3_Tokens_f( void ) {
	char inputPath[MAX_OSPATH], outputPath[MAX_OSPATH];
	char line[MAX_STRING_CHARS];
	char *contents, *cursor, *lineEnd;
	long length;
	int lineNumber;
	FILE *trace;

	if ( Cmd_Argc() != 3 ) {
		Com_Error( ERR_FATAL, "usage: sq3_tokens <input file> <output file>" );
	}
	/* Tokenizing below overwrites this command's own arguments, so copy them first. */
	Q_strncpyz( inputPath, Cmd_Argv( 1 ), sizeof( inputPath ) );
	Q_strncpyz( outputPath, Cmd_Argv( 2 ), sizeof( outputPath ) );

	contents = SQ3_ReadInput( inputPath, &length );
	trace = SQ3_OpenTrace( outputPath );
	fputs( "line\targc\targs\targv\n", trace );

	lineNumber = 0;
	for ( cursor = contents; cursor < contents + length; cursor = lineEnd + 1 ) {
		lineNumber++;
		lineEnd = strchr( cursor, '\n' );
		if ( !lineEnd ) {
			lineEnd = contents + length;
		}
		/* MAX_STRING_CHARS is the longest string id passes to Cmd_TokenizeString (q_shared.h). */
		if ( lineEnd - cursor >= (long)sizeof( line ) ) {
			Com_Error( ERR_FATAL, "sq3_tokens: line %d of %s is too long", lineNumber, inputPath );
		}
		Com_Memcpy( line, cursor, lineEnd - cursor );
		line[lineEnd - cursor] = 0;

		Cmd_TokenizeString( line );
		SQ3_WriteTokenRow( trace, lineNumber );
	}

	fclose( trace );
	free( contents );
}

void SQ3_RegisterCaptureCommands( void ) {
	Cmd_AddCommand( "sq3_identity", SQ3_Identity_f );
	Cmd_AddCommand( "sq3_tokens", SQ3_Tokens_f );
	SQ3_RegisterOpenALCommand();
#ifndef DEDICATED
	SQ3_RegisterNetworkCommand();
	SQ3_RegisterScreenCommand();
#endif
}
