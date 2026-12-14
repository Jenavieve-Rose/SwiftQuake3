/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's script tokenizer, colour codes and
info strings (q_shared.c), and the block checksum (md4.c).
*/
#include "capture.h"

extern void SkipBracedSection( char **program );
extern void SkipRestOfLine( char **data );

static char script[40000];
static char *cursor;
static char info[BIG_INFO_STRING + 1];

/* The cursor is -1 when id's is NULL. id's can stop one past the end of the text; that counts as the end. */
static void WriteCursor( const char *token ) {
	int end = strlen( script );

	FlushPrints();
	fputs( "token\t", trace );
	WriteEscaped( token );
	fprintf( trace, "\t%d\t%d\n", COM_GetCurrentParseLine(), !cursor ? -1 : cursor - script > end ? end : (int)( cursor - script ) );
}

static int RunParseStep( char **field ) {
	if ( !strcmp( field[0], "parse" ) ) {
		memset( script, 0, sizeof( script ) );
		Q_strncpyz( script, field[1], sizeof( script ) );
		cursor = script;
		COM_BeginParseSession( "script" );
	} else if ( !strcmp( field[0], "next" ) ) {
		WriteCursor( COM_ParseExt( &cursor, atoi( field[1] ) ) );
	} else if ( !strcmp( field[0], "skipbraces" ) ) {
		SkipBracedSection( &cursor );
		WriteCursor( "" );
	} else if ( !strcmp( field[0], "skipline" ) ) {
		SkipRestOfLine( &cursor );
		WriteCursor( "" );
	} else {
		return 0;
	}
	return 1;
}

static void WritePairs( void ) {
	const char *head = info;
	char key[BIG_INFO_KEY], value[BIG_INFO_VALUE];

	while ( 1 ) {
		Info_NextPair( &head, key, value );
		if ( !key[0] ) {
			break;
		}
		WriteRow( "pairkey", key );
		WriteRow( "pairvalue", value );
	}
}

static int RunInfoStep( char **field ) {
	if ( !strcmp( field[0], "infotext" ) ) {
		Q_strncpyz( info, field[1], sizeof( info ) );
	} else if ( !strcmp( field[0], "infoset" ) ) {
		Info_SetValueForKey( info, field[1], field[2] );
		WriteRow( "infotext", info );
	} else if ( !strcmp( field[0], "infosetbig" ) ) {
		Info_SetValueForKey_Big( info, field[1], field[2] );
		WriteRow( "infotext", info );
	} else if ( !strcmp( field[0], "inforemove" ) ) {
		Info_RemoveKey( info, field[1] );
		WriteRow( "infotext", info );
	} else if ( !strcmp( field[0], "infovalue" ) ) {
		WriteRow( "infovalue", Info_ValueForKey( info, field[1] ) );
	} else if ( !strcmp( field[0], "infopairs" ) ) {
		WritePairs();
	} else if ( !strcmp( field[0], "infovalid" ) ) {
		WriteRow( "infovalid", Info_Validate( field[1] ) ? "yes" : "no" );
	} else {
		return 0;
	}
	return 1;
}

/* The checksum of the bytes 0, 7, 14, … (modulo 256), plain and keyed. */
static void WriteChecksum( int length, int key ) {
	static byte block[70000];
	char text[64];
	int index;

	for ( index = 0; index < length; index++ ) {
		block[index] = index * 7;
	}
	sprintf( text, "%08x %08x", Com_BlockChecksum( block, length ), Com_BlockChecksumKey( block, length, key ) );
	WriteRow( "checksum", text );
}

int RunTextStep( int count, char **field ) {
	char text[40000];

	if ( RunParseStep( field ) || RunInfoStep( field ) ) {
		return 1;
	}
	if ( !strcmp( field[0], "colours" ) ) {
		sprintf( text, "%d", Q_PrintStrlen( field[1] ) );
		WriteRow( "length", text );
		Q_strncpyz( text, field[1], sizeof( text ) );
		WriteRow( "clean", Q_CleanStr( text ) );
	} else if ( !strcmp( field[0], "compare" ) ) {
		sprintf( text, "%d", Q_stricmp( field[1], field[2] ) );
		WriteRow( "compare", text );
	} else if ( !strcmp( field[0], "checksum" ) ) {
		WriteChecksum( atoi( field[1] ), atoi( field[2] ) );
	} else {
		return 0;
	}
	return 1;
}
