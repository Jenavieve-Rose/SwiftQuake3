/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the bytecode's own C library (bg_lib.c), which qvmfloat.py
stages with lcc's 32-bit double: qsort, the random numbers, atoi, atof, the reading sscanf does, and vsprintf. The
game module reads every number in the level's entities and writes every text it prints with these, and ranks its
players with qsort and a comparison that isn't an order, so the result depends on the algorithm.

A vsprintf argument is one 32-bit word, as the bytecode passes it: `i` and a whole number, `f` and a float's bits
in hexadecimal, `s` and text, or `n` for a null pointer. A float is written as its bits in hexadecimal.
*/
#include "capture.h"
#include <stdarg.h>

void Lib_srand( unsigned seed );
int Lib_rand( void );
float Lib_atof( const char *string );
float Lib__atof( const char **stringPtr );
int Lib_atoi( const char *string );
int Lib__atoi( const char **stringPtr );
int Lib_vsprintf( char *buffer, const char *fmt, va_list argptr );
/* bg_lib.h's comparison, which the staged copy declares for itself. */
typedef int cmp_t( const void *, const void * );
void Lib_qsort( void *a, size_t n, size_t es, cmp_t *cmp );

static const char *texts[MAX_FIELDS];

const char *Sq3Text( int index ) { return index < 0 ? NULL : texts[index]; }

static unsigned Bits( float value ) {
	unsigned bits;

	memcpy( &bits, &value, sizeof( bits ) );
	return bits;
}

/* `rand seed count`: each draw as rand, random() and crandom() give it, the macros of q_shared.h. */
static void Random( char **field ) {
	int index, count = atoi( field[2] );

	Lib_srand( (unsigned)strtoul( field[1], NULL, 10 ) );
	for ( index = 0; index < count; index++ ) {
		int draw = Lib_rand();
		float fraction = ( Lib_rand() & 0x7fff ) / ( (float)0x7fff );
		float signedFraction = 2.0f * ( ( ( Lib_rand() & 0x7fff ) / ( (float)0x7fff ) ) - 0.5f );

		fprintf( trace, "draw\t%d\t%08x\t%08x\n", draw, Bits( fraction ), Bits( signedFraction ) );
	}
}

/* `scanf count text` and `scani count text`: numbers read one after another, as sscanf's %f and %i read them. */
static void Scan( char **field, int isFloat ) {
	const char *cursor = field[2];
	int index, count = atoi( field[1] );

	fprintf( trace, isFloat ? "floats" : "integers" );
	for ( index = 0; index < count; index++ ) {
		if ( isFloat ) {
			fprintf( trace, "\t%08x", Bits( Lib__atof( &cursor ) ) );
		} else {
			fprintf( trace, "\t%d", Lib__atoi( &cursor ) );
		}
	}
	fprintf( trace, "\n" );
}

/* `format text arguments…`: vsprintf's text. */
static void Format( int count, char **field ) {
	static char buffer[8192];
	int words[MAX_FIELDS], index;

	for ( index = 2; index < count; index++ ) {
		const char *argument = field[index];

		switch ( argument[0] ) {
		case 'i': words[index - 2] = atoi( argument + 1 ); break;
		case 'f': words[index - 2] = (int)strtoul( argument + 1, NULL, 16 ); break;
		case 's': texts[index - 2] = argument + 1; words[index - 2] = index - 2; break;
		default: words[index - 2] = -1; break;
		}
	}
	Lib_vsprintf( buffer, field[1], (va_list)words );
	fprintf( trace, "text\t" );
	WriteEscaped( buffer );
	fprintf( trace, "\n" );
}

/* Compares two numbers as `SortRanks` (g_main.c) compares players: one whose last digit is 0 or 5 comes after any
other, both ways round, and the rest in order of their tens. */
static int CompareRanks( const void *first, const void *second ) {
	int a = *(const int *)first, b = *(const int *)second;
	if ( a % 5 == 0 ) {
		return 1;
	}
	if ( b % 5 == 0 ) {
		return -1;
	}
	return a / 10 < b / 10 ? -1 : a / 10 > b / 10 ? 1 : 0;
}

/* `sort numbers`: the comma-separated numbers, at most 64, as qsort leaves them. */
static void Sort( char **field ) {
	int values[64], count = 0, index;
	const char *cursor = field[1];
	while ( *cursor && count < 64 ) {
		values[count++] = atoi( cursor );
		cursor = strchr( cursor, ',' );
		if ( !cursor ) {
			break;
		}
		cursor++;
	}
	Lib_qsort( values, count, sizeof( values[0] ), CompareRanks );
	fprintf( trace, "sorted" );
	for ( index = 0; index < count; index++ ) {
		fprintf( trace, "\t%d", values[index] );
	}
	fprintf( trace, "\n" );
}

int RunLibraryStep( int count, char **field ) {
	if ( !strcmp( field[0], "rand" ) ) {
		Random( field );
	} else if ( !strcmp( field[0], "atoi" ) ) {
		fprintf( trace, "integer\t%d\n", Lib_atoi( field[1] ) );
	} else if ( !strcmp( field[0], "atof" ) ) {
		fprintf( trace, "float\t%08x\n", Bits( Lib_atof( field[1] ) ) );
	} else if ( !strcmp( field[0], "scanf" ) || !strcmp( field[0], "scani" ) ) {
		Scan( field, field[0][4] == 'f' );
	} else if ( !strcmp( field[0], "sort" ) ) {
		Sort( field );
	} else if ( !strcmp( field[0], "format" ) ) {
		Format( count, field );
	} else {
		return 0;
	}
	return 1;
}
