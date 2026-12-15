/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's keys, edit field and completion
(cl_keys.c, and Field_CompleteCommand in common.c).
*/
#include "capture.h"

#if !defined( SQ3_NETWORK ) && !defined( SQ3_CLIENT )
clientStatic_t cls;
clientConnection_t clc;
#endif
#ifndef SQ3_CLIENT
int g_console_field_width = 78;
#endif
extern int Key_StringToKeynum( char *name );
extern void Console_Key( int key );
extern void Field_CompleteCommand( field_t *field );

static const char *clipboard;

/* Field_Paste frees what it is given, so it gets a zone copy. */
char *Sys_GetClipboardData( void ) {
	return clipboard ? CopyString( clipboard ) : NULL;
}

static void WriteField( void ) {
	FlushPrints();
	fputs( "field\t", trace );
	WriteEscaped( g_consoleField.buffer );
	fprintf( trace, "\t%d\t%d\t%d\n", g_consoleField.cursor, g_consoleField.scroll, key_overstrikeMode ? 1 : 0 );
}

static int RunFieldStep( char **field ) {
	const char *character;
	int index;

	if ( !strcmp( field[0], "width" ) ) {
		/* As Con_Init does. */
		g_console_field_width = g_consoleField.widthInChars = atoi( field[1] );
		for ( index = 0; index < COMMAND_HISTORY; index++ ) {
			historyEditLines[index].widthInChars = g_console_field_width;
		}
	} else if ( !strcmp( field[0], "clear" ) ) {
		Field_Clear( &g_consoleField );
	} else if ( !strcmp( field[0], "clipboard" ) ) {
		clipboard = strdup( field[1] );
	} else if ( !strcmp( field[0], "type" ) ) {
		for ( character = field[1]; *character; character++ ) {
			Field_CharEvent( &g_consoleField, (unsigned char)*character );
		}
	} else if ( !strcmp( field[0], "edit" ) ) {
		Field_KeyDownEvent( &g_consoleField, Key_StringToKeynum( field[1] ) );
	} else if ( !strcmp( field[0], "enter" ) ) {
		muted = 1;
		Console_Key( K_ENTER );
		Cbuf_Init();
		muted = 0;
	} else if ( !strcmp( field[0], "recall" ) ) {
		Console_Key( Key_StringToKeynum( field[1] ) );
	} else if ( !strcmp( field[0], "complete" ) ) {
		Field_CompleteCommand( &g_consoleField );
	} else {
		return 0;
	}
	WriteField();
	return 1;
}

int RunKeyStep( int count, char **field ) {
	char text[64];

	if ( RunFieldStep( field ) ) {
		return 1;
	}
	if ( !strcmp( field[0], "hold" ) ) {
		/* Sets a modifier's state without running its binding. */
		keys[Key_StringToKeynum( field[1] )].down = atoi( field[2] );
	} else if ( !strcmp( field[0], "key" ) ) {
		cls.state = CA_ACTIVE;
		CL_KeyEvent( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );
		sprintf( text, "%d %d", keys[atoi( field[1] )].repeats, anykeydown );
		WriteRow( "keystate", text );
	} else if ( !strcmp( field[0], "releaseall" ) ) {
		Key_ClearStates();
	} else if ( !strcmp( field[0], "keynumber" ) ) {
		sprintf( text, "%d", Key_StringToKeynum( field[1] ) );
		WriteRow( "keynumber", text );
	} else if ( !strcmp( field[0], "keynames" ) ) {
		for ( count = 0; count < 256; count++ ) {
			WriteRow( "keyname", Key_KeynumToString( count ) );
		}
	} else if ( !strcmp( field[0], "keyfor" ) ) {
		sprintf( text, "%d", Key_GetKey( field[1] ) );
		WriteRow( "keyfor", text );
	} else {
		return 0;
	}
	return 1;
}
