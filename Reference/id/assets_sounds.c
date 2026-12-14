/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: sounds. It includes id's snd_mem.c to reach its static functions.
*/
#include "capture.h"
#include "client/snd_mem.c"

/* The number of samples converted at once. */
#define PIECE 1000000
#define min( a, b ) ( ( a ) < ( b ) ? ( a ) : ( b ) )

dma_t dma;

int RunSoundStep( int count, char **field ) {
	byte *contents;
	short *samples;
	wavinfo_t info;
	char text[128];
	int length, start;

	if ( strcmp( field[0], "sound" ) ) {
		return 0;
	}
	length = FS_ReadFile( field[1], (void **)&contents );
	if ( !contents ) {
		WriteRow( "sound", "none" );
		return 1;
	}
	info = GetWavinfo( field[1], contents, length );
	if ( !info.channels || !info.dataofs ) {
		WriteRow( "sound", "bad" );
	} else {
		/* At the file's own rate, so that nothing is resampled. */
		dma.speed = info.rate;
		samples = calloc( 2, info.samples + 1 );
		/* In pieces, because id's counter has room for 8 million samples, and some music has 11 million. */
		for ( start = 0; start < info.samples; start += PIECE ) {
			ResampleSfxRaw( samples + start, info.rate, info.width, min( info.samples - start, PIECE ),
				contents + info.dataofs + start * info.width );
		}
		sprintf( text, "%d %d %d %08x", info.rate, info.channels, info.samples,
			(unsigned)Com_BlockChecksum( samples, info.samples * 2 ) );
		WriteRow( "sound", text );
		free( samples );
	}
	FS_FreeFile( contents );
	return 1;
}
