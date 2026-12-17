/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the bots' characters, fuzzy weights and genetic selection
(be_ai_char.c, be_ai_weight.c, be_ai_gen.c). Design-doc chunk 14.7, test T14.5.

    character <file> <skill>        BotLoadCharacter, then every characteristic as `characteristic` rows
    charload <file> <skill>         BotLoadCharacter alone
    charget <handle>                every characteristic of a handle: Characteristic_Float, _Integer and _String
    charbound <handle> <index> <min> <max>
                                    Characteristic_BFloat with the bounds as floats, then _BInteger with them as ints
    chartext <handle> <index> <size>
                                    Characteristic_String into a buffer of `size` bytes filled with '#' first
    charfree <handle>               BotFreeCharacter
    charshutdown                    BotShutdownCharacters
    weights <slot> <file>           ReadWeightConfig into one of 16 slots, then its weights as `weight` rows
    weightdump <slot>               the weights of a slot again
    weightfind <slot> <name>        FindFuzzyWeight
    weighteval <slot> <seed> <count>
                                    FuzzyWeight of every weight for `count` inventories drawn from `seed`
    weightundecided <slot> <seed> <count>
                                    FuzzyWeightUndecided the same way; the library's rand is `botrandom`'s
    weightevolve <slot>             EvolveWeightConfig
    weightbreed <first> <second> <child>
                                    InterbreedWeightConfigs
    weightscale <slot> <name> <scale>
                                    ScaleWeight
    weightrange <slot> <scale>      ScaleFuzzyBalanceRange
    weightfree <slot>               FreeWeightConfig, emptying the slot
    weightshutdown                  BotShutdownWeights, emptying every slot
    genetic <ranking>...            GeneticParentsAndChildSelection
    geneticmany <count> <ranking>   GeneticParentsAndChildSelection with `count` equal rankings

A verb on an empty slot, but `weights` and `weightdump`, does nothing. A characteristic row is the index, Characteristic_Float's bits, Characteristic_Integer, and the text
Characteristic_String leaves in a 256-byte buffer that held "-". A weight row is its number, name and cases: each
case is `[slot value type weight minimum maximum]` with the floats as bits, a nested switch follows its case in
braces, and the cases of a switch follow one another. An inventory is 256 counts, each 0 a quarter of the time,
else below 4, 250 or 1000 a quarter each (Q_rand, as the other bot verbs draw).
*/
#include "capture.h"
#include "bots.h"
#include "botlib/l_libvar.h"
#include "game/be_ai_char.h"
#include "game/be_ai_gen.h"
#include "botlib/be_ai_weight.h"

/* Functions of the files under test that no header names. */
void BotShutdownCharacters( void );
void ScaleFuzzyBalanceRange( weightconfig_t *config, float scale );

/* The characteristics the game may read (be_ai_char.c). */
#define MAX_CHARACTERISTICS 80
#define SLOTS 16
#define INVENTORY 256

static weightconfig_t *slots[SLOTS];

static int seed;

static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static unsigned Bits( float value ) { return *(unsigned *)&value; }

static void Ready( void ) {
	if ( !botExport ) {
		SetUpBotImports();
	}
}

static void WriteCharacteristics( int handle ) {
	char text[256];
	float value;
	int index, number;

	for ( index = 0; index < MAX_CHARACTERISTICS; index++ ) {
		value = botExport->ai.Characteristic_Float( handle, index );
		number = botExport->ai.Characteristic_Integer( handle, index );
		Q_strncpyz( text, "-", sizeof( text ) );
		botExport->ai.Characteristic_String( handle, index, text, sizeof( text ) );
		FlushPrints();
		fprintf( trace, "characteristic\t%d\t%08x\t%d\t", index, Bits( value ), number );
		WriteEscaped( text );
		fputc( '\n', trace );
	}
}

static void WriteCases( fuzzyseperator_t *separator ) {
	for ( ; separator; separator = separator->next ) {
		fprintf( trace, "[%d %d %d %08x %08x %08x]", separator->index, separator->value, separator->type,
			Bits( separator->weight ), Bits( separator->minweight ), Bits( separator->maxweight ) );
		if ( separator->child ) {
			fputc( '{', trace );
			WriteCases( separator->child );
			fputc( '}', trace );
		}
	}
}

static void WriteWeights( int slot ) {
	weightconfig_t *config = slots[slot];
	int index;

	FlushPrints();
	if ( !config ) {
		fprintf( trace, "weights\t0\n" );
		return;
	}
	fprintf( trace, "weights\t%d\t", config->numweights );
	WriteEscaped( config->filename );
	fputc( '\n', trace );
	for ( index = 0; index < config->numweights; index++ ) {
		fprintf( trace, "weight\t%d\t", index );
		WriteEscaped( config->weights[index].name );
		fputc( '\t', trace );
		WriteCases( config->weights[index].firstseperator );
		fputc( '\n', trace );
	}
}

static void DrawInventory( int *inventory ) {
	static const int limits[] = { 1, 4, 250, 1000 };
	int index;

	for ( index = 0; index < INVENTORY; index++ ) {
		inventory[index] = Choice( limits[Choice( 4 )] );
	}
}

/* Writes each weight of a slot for `count` inventories, one row for each inventory. */
static void Evaluate( int slot, int count, qboolean undecided ) {
	weightconfig_t *config = slots[slot];
	int inventory[INVENTORY], draw, index;
	float value;

	if ( !config ) {
		return;
	}
	for ( draw = 0; draw < count; draw++ ) {
		DrawInventory( inventory );
		FlushPrints();
		fprintf( trace, "%s\t%d\t", undecided ? "undecided" : "fuzzy", draw );
		for ( index = 0; index < config->numweights; index++ ) {
			value = undecided ? FuzzyWeightUndecided( inventory, config, index ) : FuzzyWeight( inventory, config, index );
			fprintf( trace, "%s%08x", index ? " " : "", Bits( value ) );
		}
		fputc( '\n', trace );
	}
}

static void Genetic( int count, const float *rankings ) {
	int first = -1, second = -1, child = -1, picked;

	picked = botExport->ai.GeneticParentsAndChildSelection( count, (float *)rankings, &first, &second, &child );
	FlushPrints();
	fprintf( trace, "genetic\t%d\t%d\t%d\t%d\n", picked, first, second, child );
}

static int RunCharacterStep( int count, char **field ) {
	char text[16], buffer[256];
	int handle;

	if ( !strcmp( field[0], "character" ) ) {
		Ready();
		handle = botExport->ai.BotLoadCharacter( field[1], (float)atof( field[2] ) );
		Com_sprintf( text, sizeof( text ), "%d", handle );
		WriteRow( "handle", text );
		if ( handle ) {
			WriteCharacteristics( handle );
		}
	} else if ( !strcmp( field[0], "charload" ) ) {
		Ready();
		Com_sprintf( text, sizeof( text ), "%d", botExport->ai.BotLoadCharacter( field[1], (float)atof( field[2] ) ) );
		WriteRow( "handle", text );
	} else if ( !strcmp( field[0], "charget" ) ) {
		WriteCharacteristics( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "charbound" ) ) {
		handle = atoi( field[1] );
		Com_sprintf( text, sizeof( text ), "%08x",
			Bits( botExport->ai.Characteristic_BFloat( handle, atoi( field[2] ), (float)atof( field[3] ),
				(float)atof( field[4] ) ) ) );
		WriteRow( "bfloat", text );
		Com_sprintf( text, sizeof( text ), "%d",
			botExport->ai.Characteristic_BInteger( handle, atoi( field[2] ), atoi( field[3] ), atoi( field[4] ) ) );
		WriteRow( "binteger", text );
	} else if ( !strcmp( field[0], "chartext" ) ) {
		memset( buffer, '#', sizeof( buffer ) );
		buffer[sizeof( buffer ) - 1] = 0;
		botExport->ai.Characteristic_String( atoi( field[1] ), atoi( field[2] ), buffer, atoi( field[3] ) );
		WriteRow( "text", buffer );
	} else if ( !strcmp( field[0], "charfree" ) ) {
		botExport->ai.BotFreeCharacter( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "charshutdown" ) ) {
		BotShutdownCharacters();
	} else {
		return 0;
	}
	return 1;
}

static int RunGeneticStep( int count, char **field ) {
	float rankings[300];
	int index, number;

	if ( !strcmp( field[0], "genetic" ) ) {
		Ready();
		for ( index = 1; index < count && index <= 256; index++ ) {
			rankings[index - 1] = (float)atof( field[index] );
		}
		Genetic( count - 1, rankings );
	} else if ( !strcmp( field[0], "geneticmany" ) ) {
		Ready();
		number = atoi( field[1] );
		for ( index = 0; index < number && index < 300; index++ ) {
			rankings[index] = (float)atof( field[2] );
		}
		Genetic( number, rankings );
	} else {
		return 0;
	}
	return 1;
}

int RunBotWeightStep( int count, char **field ) {
	char text[16];
	int slot;

	if ( RunCharacterStep( count, field ) || RunGeneticStep( count, field ) ) {
		return 1;
	}
	static const char *const verbs[] = { "weights", "weightdump", "weightfind", "weighteval", "weightundecided",
		"weightevolve", "weightbreed", "weightscale", "weightrange", "weightfree", "weightshutdown", NULL };
	int verb;

	for ( verb = 0; verbs[verb] && strcmp( field[0], verbs[verb] ); verb++ ) {
	}
	if ( !verbs[verb] ) {
		return 0;
	}
	slot = count > 1 ? atoi( field[1] ) : 0;
	/* A verb on an empty slot, one whose file id could not read, does nothing. */
	if ( strcmp( field[0], "weights" ) && strcmp( field[0], "weightshutdown" ) && strcmp( field[0], "weightdump" )
		&& ( !slots[slot] || ( !strcmp( field[0], "weightbreed" ) && ( !slots[atoi( field[2] )] || !slots[atoi( field[3] )] ) ) ) ) {
		return 1;
	}
	if ( !strcmp( field[0], "weights" ) ) {
		Ready();
		slots[slot] = ReadWeightConfig( field[2] );
		WriteWeights( slot );
	} else if ( !strcmp( field[0], "weightdump" ) ) {
		WriteWeights( slot );
	} else if ( !strcmp( field[0], "weightfind" ) ) {
		Com_sprintf( text, sizeof( text ), "%d", FindFuzzyWeight( slots[slot], field[2] ) );
		WriteRow( "find", text );
	} else if ( !strcmp( field[0], "weighteval" ) || !strcmp( field[0], "weightundecided" ) ) {
		seed = atoi( field[2] );
		Evaluate( slot, atoi( field[3] ), field[0][6] == 'u' );
	} else if ( !strcmp( field[0], "weightevolve" ) ) {
		EvolveWeightConfig( slots[slot] );
	} else if ( !strcmp( field[0], "weightbreed" ) ) {
		InterbreedWeightConfigs( slots[slot], slots[atoi( field[2] )], slots[atoi( field[3] )] );
	} else if ( !strcmp( field[0], "weightscale" ) ) {
		ScaleWeight( slots[slot], field[2], (float)atof( field[3] ) );
	} else if ( !strcmp( field[0], "weightrange" ) ) {
		ScaleFuzzyBalanceRange( slots[slot], (float)atof( field[2] ) );
	} else if ( !strcmp( field[0], "weightfree" ) ) {
		FreeWeightConfig( slots[slot] );
		slots[slot] = NULL;
	} else if ( !strcmp( field[0], "weightshutdown" ) ) {
		BotShutdownWeights();
		memset( slots, 0, sizeof( slots ) );
	} else {
		return 0;
	}
	FlushPrints();
	return 1;
}
