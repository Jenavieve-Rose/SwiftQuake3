/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's command buffer (cmd.c) and cvars (cvar.c).
*/
#include "capture.h"

typedef struct { byte *data; int maxsize; int cursize; } bufferState_t;	/* cmd_t in cmd.c */
extern bufferState_t cmd_text;
extern int cmd_wait;
extern cvar_t *cvar_vars;
extern cvar_t *Cvar_Set2( const char *name, const char *value, qboolean force );
extern int Com_Filter( char *filter, char *name, int casesensitive );

/* A registered command that records its arguments. */
static void Probe_f( void ) {
	int index;

	FlushPrints();
	fprintf( trace, "probe\t%d", Cmd_Argc() );
	for ( index = 0; index < Cmd_Argc(); index++ ) {
		fputc( '\t', trace );
		WriteEscaped( Cmd_Argv( index ) );
	}
	fputc( '\n', trace );
}

static void WriteVariable( const char *name ) {
	cvar_t *variable;

	FlushPrints();
	for ( variable = cvar_vars; variable; variable = variable->next ) {
		if ( !Q_stricmp( variable->name, name ) ) {
			break;
		}
	}
	if ( !variable ) {
		fputs( "variable\tmissing\n", trace );
		return;
	}
	fputs( "variable\t", trace );
	WriteEscaped( variable->name );
	fputc( '\t', trace );
	WriteEscaped( variable->string );
	fputc( '\t', trace );
	WriteEscaped( variable->resetString );
	fputc( '\t', trace );
	WriteEscaped( variable->latchedString ? variable->latchedString : "-" );
	fprintf( trace, "\t%d\t%d\t%d\t%08x\t%d\n", variable->flags, variable->modified ? 1 : 0,
		variable->modificationCount, *(unsigned int *)&variable->value, variable->integer );
}

/* Kind 0 adds, 1 inserts, 2 executes at once. */
static void WriteRepeated( int kind, int count, const char *text ) {
	static char block[40000];
	int index;

	block[0] = 0;
	for ( index = 0; index < count; index++ ) {
		strcat( block, text );
	}
	if ( kind == 2 ) {
		Cbuf_ExecuteText( EXEC_NOW, block );
	} else if ( kind ) {
		Cbuf_InsertText( block );
	} else {
		Cbuf_AddText( block );
	}
}

static int RunBufferStep( char **field ) {
	char state[64];

	if ( !strcmp( field[0], "add" ) ) {
		Cbuf_AddText( field[1] );
	} else if ( !strcmp( field[0], "addrepeated" ) ) {
		WriteRepeated( 0, atoi( field[1] ), field[2] );
	} else if ( !strcmp( field[0], "insertrepeated" ) ) {
		WriteRepeated( 1, atoi( field[1] ), field[2] );
	} else if ( !strcmp( field[0], "nowrepeated" ) ) {
		WriteRepeated( 2, atoi( field[1] ), field[2] );
	} else if ( !strcmp( field[0], "insert" ) ) {
		Cbuf_InsertText( field[1] );
	} else if ( !strcmp( field[0], "now" ) ) {
		Cbuf_ExecuteText( EXEC_NOW, field[1] );
	} else if ( !strcmp( field[0], "run" ) ) {
		Cbuf_Execute();
	} else if ( !strcmp( field[0], "buffer" ) ) {
		sprintf( state, "%d %d", cmd_text.cursize, cmd_wait );
		WriteRow( "buffer", state );
	} else if ( !strcmp( field[0], "command" ) ) {
		Cmd_AddCommand( field[1], Probe_f );
	} else if ( !strcmp( field[0], "placeholder" ) ) {
		Cmd_AddCommand( field[1], NULL );
	} else if ( !strcmp( field[0], "remove" ) ) {
		Cmd_RemoveCommand( field[1] );
	} else {
		return 0;
	}
	return 1;
}

int RunConsoleStep( int count, char **field ) {
	char text[64];
	int index;

	if ( RunBufferStep( field ) ) {
		return 1;
	}
	if ( !strcmp( field[0], "get" ) ) {
		Cvar_Get( field[1], field[2], atoi( field[3] ) );
	} else if ( !strcmp( field[0], "force" ) ) {
		Cvar_Set( field[1], field[2] );
	} else if ( !strcmp( field[0], "user" ) ) {
		Cvar_Set2( field[1], field[2], qfalse );
	} else if ( !strcmp( field[0], "number" ) ) {
		Cvar_SetValue( field[1], atof( field[2] ) );
	} else if ( !strcmp( field[0], "resetcheats" ) ) {
		Cvar_SetCheatState();
	} else if ( !strcmp( field[0], "fill" ) ) {
		for ( index = 0; index < atoi( field[1] ); index++ ) {
			sprintf( text, "fill%d", index );
			Cvar_Get( text, "0", 0 );
		}
	} else if ( !strcmp( field[0], "var" ) ) {
		WriteVariable( field[1] );
	} else if ( !strcmp( field[0], "modified" ) ) {
		sprintf( text, "%d", cvar_modifiedFlags );
		WriteRow( "modified", text );
		cvar_modifiedFlags = 0;
	} else if ( !strcmp( field[0], "info" ) ) {
		WriteRow( "info", Cvar_InfoString( atoi( field[1] ) ) );
	} else if ( !strcmp( field[0], "biginfo" ) ) {
		WriteRow( "biginfo", Cvar_InfoString_Big( atoi( field[1] ) ) );
	} else if ( !strcmp( field[0], "filter" ) ) {
		WriteRow( "filter", Com_Filter( field[1], field[2], qfalse ) ? "yes" : "no" );
	} else {
		return 0;
	}
	return 1;
}
