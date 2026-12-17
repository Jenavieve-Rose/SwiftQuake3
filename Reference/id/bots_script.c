/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the bot library's script reader, precompiler, structure
reader and library variables (l_script.c, l_precomp.c, l_struct.c, l_libvar.c). Design-doc chunk 14.1.

    botclock <seconds>              the time __DATE__ and __TIME__ give (Sq3_BotClock, an edit of l_precomp.c)
    pcdefine <text>                 PC_AddGlobalDefine
    pcclear                         PC_RemoveAllGlobalDefines
    pcbase <folder>                 PC_SetBaseFolder
    pcload <path>                   PC_LoadSourceHandle
    pcread <handle> <count>         PC_ReadTokenHandle until a read fails or count reads
    pcline <handle>                 PC_SourceFileAndLine
    pcfree <handle>                 PC_FreeSourceHandle
    pccheck                         PC_CheckOpenSourceHandles
    pcsource <path> <count> [builtins]   LoadSourceFile, then PC_ReadToken; `builtins` adds PC_AddBuiltinDefines
    pcmemory <name> <count> <text>  LoadSourceMemory, then PC_ReadToken
    pcsteps <path> <op>...          LoadSourceFile, then one PC_ call for each op (RunSourceOp)
    pcstruct <path> <count>         LoadSourceFile, then ReadStructure of the test structure `count` times
    psmemory <flags> <count> <text> LoadScriptMemory with SetScriptFlags, then PS_ReadToken
    psfile <path> <count>           LoadScriptFile, then PS_ReadToken
    pssteps <flags> <text> <op>...  LoadScriptMemory, then one PS_ call for each op (RunScriptOp)
    libvarset <name> <text>         LibVarSet
    libvar <name> <text>            LibVar
    libvarget <name>                LibVarGetString, LibVarGetValue, LibVarChanged
    libvarnotmod <name>             LibVarSetNotModified
    libvarclear                     LibVarDeAllocAll

A token row is `token`, whether it was read, type, subtype, the whole value, the floating-point value's bits, then
for a full token its line, lines crossed and bytes of white space before it, and last its text. Each read stops at
the first failure, which is written too: id's token is what it is after the failure.
*/
#include "capture.h"
#include "bots.h"
#include "l_script.h"
#include "l_precomp.h"
#include "l_struct.h"
#include "l_libvar.h"
#include <time.h>

/* The botlib's own declarations that its headers keep to itself. */
void PC_RemoveAllGlobalDefines( void );
void PC_CheckOpenSourceHandles( void );
void PS_SetBaseFolder( char *path );
void PC_AddBuiltinDefines( source_t *source );
void LibVarDeAllocAll( void );

/* The clock __DATE__ and __TIME__ read in universal time, so runs are alike (an edit of l_precomp.c). */
extern time_t Sq3_BotClock;

static void BeginRow( const char *label ) {
	FlushPrints();
	fputs( label, trace );
}

static void Field( const char *text ) {
	fputc( '\t', trace );
	WriteEscaped( text );
}

static void Number( int value ) {
	fprintf( trace, "\t%d", value );
}

static void EndRow( void ) {
	fputc( '\n', trace );
}

/* A token of l_script.h with everything the precompiler keeps of it. */
static void WriteToken( int read, const token_t *token ) {
	double value = (double)token->floatvalue;

	BeginRow( "token" );
	Number( read );
	Number( token->type );
	Number( token->subtype );
	fprintf( trace, "\t%u\t%016llx", (unsigned)token->intvalue, *(unsigned long long *)&value );
	Number( token->line );
	Number( token->linescrossed );
	/* A read that finds only white space sets where it starts but not where it ends. */
	Number( token->endwhitespace_p ? (int)( token->endwhitespace_p - token->whitespace_p ) : 0 );
	Field( token->string );
	EndRow();
}

/* A token as the modules get it (pc_token_t). */
static void WriteHandleToken( int read, const pc_token_t *token ) {
	BeginRow( "token" );
	Number( read );
	Number( token->type );
	Number( token->subtype );
	Number( token->intvalue );
	fputc( '\t', trace );
	WriteFloatBits( &token->floatvalue, 1 );
	Field( token->string );
	EndRow();
}

static void ReadSource( source_t *source, int count ) {
	token_t token;
	int read = 1;

	BeginRow( "source" );
	Number( source != NULL );
	EndRow();
	if ( !source ) {
		return;
	}
	while ( read && count-- > 0 ) {
		read = PC_ReadToken( source, &token );
		WriteToken( read, &token );
	}
	BeginRow( "at" );
	Field( source->scriptstack->filename );
	Number( source->scriptstack->line );
	EndRow();
	FreeSource( source );
}

static void ReadScript( script_t *script, int count ) {
	token_t token;
	int read = 1;

	BeginRow( "script" );
	Number( script != NULL );
	EndRow();
	if ( !script ) {
		return;
	}
	while ( read && count-- > 0 ) {
		read = PS_ReadToken( script, &token );
		WriteToken( read, &token );
	}
	BeginRow( "end" );
	Number( EndOfScript( script ) );
	Number( script->line );
	EndRow();
	FreeScript( script );
}

/* `kind,subtype` of an op. */
static void TypeOf( const char *text, int *type, int *subtype ) {
	*type = atoi( text );
	*subtype = atoi( strchr( text, ',' ) ? strchr( text, ',' ) + 1 : "0" );
}

/* expect=TEXT, type=KIND,SUBTYPE, any, check=TEXT, checktype=KIND,SUBTYPE, skip=TEXT, unread, read */
static void RunSourceOp( source_t *source, const char *op ) {
	token_t token;
	int type, subtype, result;

	memset( &token, 0, sizeof( token ) );
	if ( !strncmp( op, "expect=", 7 ) ) {
		result = PC_ExpectTokenString( source, (char *)op + 7 );
	} else if ( !strncmp( op, "type=", 5 ) ) {
		TypeOf( op + 5, &type, &subtype );
		result = PC_ExpectTokenType( source, type, subtype, &token );
	} else if ( !strcmp( op, "any" ) ) {
		result = PC_ExpectAnyToken( source, &token );
	} else if ( !strncmp( op, "check=", 6 ) ) {
		result = PC_CheckTokenString( source, (char *)op + 6 );
	} else if ( !strncmp( op, "checktype=", 10 ) ) {
		TypeOf( op + 10, &type, &subtype );
		result = PC_CheckTokenType( source, type, subtype, &token );
	} else if ( !strncmp( op, "skip=", 5 ) ) {
		result = PC_SkipUntilString( source, (char *)op + 5 );
	} else if ( !strcmp( op, "unread" ) ) {
		PC_UnreadLastToken( source );
		result = 1;
	} else {
		result = PC_ReadToken( source, &token );
	}
	BeginRow( "op" );
	Number( result );
	EndRow();
	WriteToken( result, &token );
}

/* The same ops on a script, and int and float for ReadSignedInt and ReadSignedFloat, skipto=TEXT for ScriptSkipTo. */
static void RunScriptOp( script_t *script, const char *op ) {
	token_t token;
	int type, subtype, result;
	double value;

	memset( &token, 0, sizeof( token ) );
	if ( !strncmp( op, "expect=", 7 ) ) {
		result = PS_ExpectTokenString( script, (char *)op + 7 );
	} else if ( !strncmp( op, "type=", 5 ) ) {
		TypeOf( op + 5, &type, &subtype );
		result = PS_ExpectTokenType( script, type, subtype, &token );
	} else if ( !strcmp( op, "any" ) ) {
		result = PS_ExpectAnyToken( script, &token );
	} else if ( !strncmp( op, "check=", 6 ) ) {
		result = PS_CheckTokenString( script, (char *)op + 6 );
	} else if ( !strncmp( op, "checktype=", 10 ) ) {
		TypeOf( op + 10, &type, &subtype );
		result = PS_CheckTokenType( script, type, subtype, &token );
	} else if ( !strncmp( op, "skip=", 5 ) ) {
		result = PS_SkipUntilString( script, (char *)op + 5 );
	} else if ( !strncmp( op, "skipto=", 7 ) ) {
		result = ScriptSkipTo( script, (char *)op + 7 );
	} else if ( !strcmp( op, "unread" ) ) {
		PS_UnreadLastToken( script );
		result = 1;
	} else if ( !strcmp( op, "int" ) ) {
		result = ReadSignedInt( script );
		BeginRow( "op" );
		Number( result );
		EndRow();
		return;
	} else if ( !strcmp( op, "float" ) ) {
		value = ReadSignedFloat( script );
		BeginRow( "op" );
		fprintf( trace, "\t%016llx", *(unsigned long long *)&value );
		EndRow();
		return;
	} else {
		result = PS_ReadToken( script, &token );
	}
	BeginRow( "op" );
	Number( result );
	EndRow();
	WriteToken( result, &token );
}

/* A structure with a field of every kind ReadStructure knows. */
typedef struct {
	int a;
	float b;
	char s[MAX_STRINGFIELD];
} sq3_inner_t;

typedef struct {
	char name[MAX_STRINGFIELD];
	int number;
	unsigned int unsignedNumber;
	int bounded;
	char letter;
	unsigned char byte;
	float speed;
	float limit;
	float vector[3];
	int list[4];
	sq3_inner_t inner;
} sq3_outer_t;

static fielddef_t innerFields[] = {
	{ "a", (int)(size_t)&( (sq3_inner_t *)0 )->a, FT_INT },
	{ "b", (int)(size_t)&( (sq3_inner_t *)0 )->b, FT_FLOAT },
	{ "s", (int)(size_t)&( (sq3_inner_t *)0 )->s, FT_STRING },
	{ NULL, 0, 0 }
};
static structdef_t innerStructure = { sizeof( sq3_inner_t ), innerFields };

#define OUTER( field ) (int)(size_t)&( (sq3_outer_t *)0 )->field
static fielddef_t outerFields[] = {
	{ "name", OUTER( name ), FT_STRING },
	{ "number", OUTER( number ), FT_INT },
	{ "unsigned", OUTER( unsignedNumber ), FT_INT | FT_UNSIGNED },
	{ "bounded", OUTER( bounded ), FT_INT | FT_BOUNDED, 0, -10.5f, 20.25f },
	{ "letter", OUTER( letter ), FT_CHAR },
	{ "byte", OUTER( byte ), FT_CHAR | FT_UNSIGNED },
	{ "speed", OUTER( speed ), FT_FLOAT },
	{ "limit", OUTER( limit ), FT_FLOAT | FT_BOUNDED, 0, -1.5f, 2.5f },
	{ "vector", OUTER( vector ), FT_FLOAT | FT_ARRAY, 3 },
	{ "list", OUTER( list ), FT_INT | FT_ARRAY, 4 },
	{ "inner", OUTER( inner ), FT_STRUCT, 0, 0, 0, &innerStructure },
	{ NULL, 0, 0 }
};
static structdef_t outerStructure = { sizeof( sq3_outer_t ), outerFields };

static void ReadStructures( source_t *source, int count ) {
	sq3_outer_t value;
	int index, read;

	BeginRow( "source" );
	Number( source != NULL );
	EndRow();
	if ( !source ) {
		return;
	}
	while ( count-- > 0 ) {
		memset( &value, 0, sizeof( value ) );
		read = ReadStructure( source, &outerStructure, (char *)&value );
		BeginRow( "struct" );
		Number( read );
		Field( value.name );
		fprintf( trace, "\t%d\t%u\t%d\t%d\t%u\t", value.number, value.unsignedNumber, value.bounded, value.letter,
			value.byte );
		WriteFloatBits( &value.speed, 1 );
		fputc( '\t', trace );
		WriteFloatBits( &value.limit, 1 );
		fputc( '\t', trace );
		WriteFloatBits( value.vector, 3 );
		for ( index = 0; index < 4; index++ ) {
			Number( value.list[index] );
		}
		Number( value.inner.a );
		fputc( '\t', trace );
		WriteFloatBits( &value.inner.b, 1 );
		Field( value.inner.s );
		EndRow();
	}
	FreeSource( source );
}

static void WriteVariable( const char *label, const char *name ) {
	float value = LibVarGetValue( (char *)name );

	BeginRow( label );
	Number( LibVarGet( (char *)name ) != NULL );
	Field( LibVarGetString( (char *)name ) );
	fputc( '\t', trace );
	WriteFloatBits( &value, 1 );
	Number( LibVarChanged( (char *)name ) );
	EndRow();
}

int RunBotScriptStep( int count, char **field ) {
	pc_token_t handleToken;
	script_t *script;
	char name[MAX_QPATH];
	int handle, read, line, index, limit;

	if ( !botExport ) {
		SetUpBotImports();
	}
	if ( !strcmp( field[0], "botclock" ) ) {
		Sq3_BotClock = (time_t)strtoll( field[1], NULL, 10 );
	} else if ( !strcmp( field[0], "pcdefine" ) ) {
		BeginRow( "define" );
		Number( PC_AddGlobalDefine( field[1] ) );
		EndRow();
	} else if ( !strcmp( field[0], "pcclear" ) ) {
		PC_RemoveAllGlobalDefines();
	} else if ( !strcmp( field[0], "pcbase" ) ) {
		PC_SetBaseFolder( count > 1 ? field[1] : "" );
	} else if ( !strcmp( field[0], "pcload" ) ) {
		BeginRow( "handle" );
		Number( PC_LoadSourceHandle( field[1] ) );
		EndRow();
	} else if ( !strcmp( field[0], "pcread" ) ) {
		handle = atoi( field[1] );
		limit = atoi( field[2] );
		for ( read = 1, index = 0; read && index < limit; index++ ) {
			memset( &handleToken, 0, sizeof( handleToken ) );
			read = PC_ReadTokenHandle( handle, &handleToken );
			WriteHandleToken( read, &handleToken );
		}
	} else if ( !strcmp( field[0], "pcline" ) ) {
		name[0] = 0;
		line = -1;
		BeginRow( "file" );
		Number( PC_SourceFileAndLine( atoi( field[1] ), name, &line ) );
		Field( name );
		Number( line );
		EndRow();
	} else if ( !strcmp( field[0], "pcfree" ) ) {
		BeginRow( "free" );
		Number( PC_FreeSourceHandle( atoi( field[1] ) ) );
		EndRow();
	} else if ( !strcmp( field[0], "pccheck" ) ) {
		PC_CheckOpenSourceHandles();
	} else if ( !strcmp( field[0], "pcsource" ) ) {
		source_t *source = LoadSourceFile( field[1] );

		if ( source && count > 3 && !strcmp( field[3], "builtins" ) ) {
			PC_AddBuiltinDefines( source );
		}
		ReadSource( source, atoi( field[2] ) );
	} else if ( !strcmp( field[0], "pcmemory" ) ) {
		ReadSource( LoadSourceMemory( field[3], strlen( field[3] ), field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "pcsteps" ) ) {
		source_t *source = LoadSourceFile( field[1] );

		BeginRow( "source" );
		Number( source != NULL );
		EndRow();
		if ( source ) {
			for ( index = 2; index < count; index++ ) {
				RunSourceOp( source, field[index] );
			}
			FreeSource( source );
		}
	} else if ( !strcmp( field[0], "pcstruct" ) ) {
		ReadStructures( LoadSourceFile( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "psmemory" ) ) {
		script = LoadScriptMemory( field[3], strlen( field[3] ), "memory" );
		SetScriptFlags( script, atoi( field[1] ) );
		ReadScript( script, atoi( field[2] ) );
	} else if ( !strcmp( field[0], "psfile" ) ) {
		ReadScript( LoadScriptFile( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "pssteps" ) ) {
		script = LoadScriptMemory( field[2], strlen( field[2] ), "memory" );
		SetScriptFlags( script, atoi( field[1] ) );
		for ( index = 3; index < count; index++ ) {
			RunScriptOp( script, field[index] );
		}
		FreeScript( script );
	} else if ( !strcmp( field[0], "libvarset" ) ) {
		LibVarSet( field[1], field[2] );
	} else if ( !strcmp( field[0], "libvar" ) ) {
		LibVar( field[1], field[2] );
		WriteVariable( "libvar", field[1] );
	} else if ( !strcmp( field[0], "libvarget" ) ) {
		WriteVariable( "libvarget", field[1] );
	} else if ( !strcmp( field[0], "libvarnotmod" ) ) {
		LibVarSetNotModified( field[1] );
	} else if ( !strcmp( field[0], "libvarclear" ) ) {
		LibVarDeAllocAll();
	} else {
		return 0;
	}
	return 1;
}
