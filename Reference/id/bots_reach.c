/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the area awareness system's own computations, which the
map compiler also runs and the library runs when told to (`forcereachability`, `forceclustering`, `forcewrite`,
`aasoptimize`): be_aas_reach.c's reachabilities, be_aas_cluster.c's clusters, be_aas_optimize.c and be_aas_file.c's
writing. Design-doc chunk 14.4.

    reachbuild <step> <frames>   AAS_StartFrame every <step> seconds until the map is initialized or <frames> have run
    reachfile <path>             the size and CRC-32 of a file under the capture folder, as written by AAS_WriteAASFile

After `reachbuild`, `aaslumps` and `aasdump` (bots_navigation.c) show what was made. The library prints its progress
each frame; a frame stops early after a second (Sys_MilliSeconds), which a fast machine never meets.
*/
#include "capture.h"
#include "bots.h"
#include "botlib/aasfile.h"
#include "game/be_aas.h"
#include "botlib/be_aas_def.h"

extern aas_t aasworld;

int AAS_StartFrame( float time );

static void Build( float step, int frames ) {
	int frame;
	float time = 0;
	char text[64];

	for ( frame = 0; frame < frames && aasworld.loaded && !aasworld.initialized; frame++ ) {
		time += step;
		AAS_StartFrame( time );
	}
	Com_sprintf( text, sizeof( text ), "%d %d %d", frame, aasworld.initialized, aasworld.savefile );
	WriteRow( "reachbuild", text );
}

/* The CRC-32 of zlib and Python's zlib.crc32, bit by bit. */
static unsigned Crc32( unsigned crc, const unsigned char *bytes, size_t length ) {
	int bit;

	crc = ~crc;
	while ( length-- ) {
		crc ^= *bytes++;
		for ( bit = 0; bit < 8; bit++ ) {
			crc = ( crc >> 1 ) ^ ( 0xedb88320u & -( crc & 1 ) );
		}
	}
	return ~crc;
}

static void FileDigest( const char *path ) {
	FILE *file = fopen( path, "rb" );
	unsigned char buffer[65536];
	unsigned crc = 0;
	size_t length, total = 0;
	char text[64];

	if ( !file ) {
		WriteRow( "reachfile", "missing" );
		return;
	}
	while ( ( length = fread( buffer, 1, sizeof( buffer ), file ) ) > 0 ) {
		crc = Crc32( crc, buffer, length );
		total += length;
	}
	fclose( file );
	Com_sprintf( text, sizeof( text ), "%d %08x", (int)total, crc );
	WriteRow( "reachfile", text );
}

int RunBotReachabilityStep( int count, char **field ) {
	if ( !strcmp( field[0], "reachbuild" ) ) {
		Build( (float)atof( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "reachfile" ) ) {
		FileDigest( field[1] );
	} else {
		return 0;
	}
	return 1;
}
