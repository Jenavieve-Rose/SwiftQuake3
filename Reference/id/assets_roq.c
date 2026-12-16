/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: RoQ films through id's own decoder. It includes cl_cin.c to reach its static
functions and state, and stands in for the client, the sound system and the renderer around it.

    film <name> <flags> [<chunks>]

plays a film with CIN_PlayCinematic and then reads its chunks with RoQInterrupt, as CIN_RunCinematic does but
without a clock: until the film stops playing, or after <chunks> chunks. After each chunk come a "sound" row for
each block of samples it gave the sound system (their count, channels and CRC-32), a "restart" row where it set the
sound system's time, a "looped" row when it started again (which CIN_RunCinematic turns back to playing), and a
"frame" row when it drew one (frames drawn, the frame's size, and the CRC-32 of its pixels). Last comes a "film" row
with the handle, status, frames drawn and id's count of what was read. The harness then closes the film with
RoQShutdown, as CIN_RunCinematic does at a film's end, and frees the slot without clearing it, so that the next film
reuses it with what this one left.

The other verbs call id's functions as the client and the modules do, on a clock that "filmclock <start> <step>"
sets, which moves on by <step> each time it is read: "cinplay <name> <x> <y> <width> <height> <flags>",
"cinrun <handle>", "cinstop <handle>", "cinextents <handle> <x> <y> <width> <height>", "cindraw <handle>",
"cinupload <handle>", "screenrun", "screendraw", "screenstop", "closeall", "video <width> <height>" (the screen's
size) and "cinema" (only the rows below). Each writes what id's code returned, the renderer's and sound system's
calls as client_renderer.c and client_sound.c write them, then a "cinema" row (the connection state, CL_handle,
currentHandle and cin.currentHandle) and a "slot" row for each slot with a file name. The console's "cinematic"
command (CL_PlayCinematic_f) runs through "now".
*/
#include "client/cl_cin.c"

/*
capture.h's and assets.c's, declared here: cl_cin.c brings client.h, whose headers can't be included twice, and
assets.h the renderer's, which clash with the client's.
*/
void WriteRow( const char *label, const char *text );
void QDECL WriteFormatted( const char *label, const char *format, ... );

refexport_t re;
vm_t *uivm;
cvar_t *cl_inGameVideo;
int s_rawend, s_soundtime, s_paintedtime;

static unsigned Crc( const byte *data, int length ) {
	unsigned crc = 0xffffffff;
	int index, bit;

	for ( index = 0; index < length; index++ ) {
		crc ^= data[index];
		for ( bit = 0; bit < 8; bit++ ) {
			crc = ( crc >> 1 ) ^ ( 0xedb88320 & -( crc & 1 ) );
		}
	}
	return ~crc;
}

/* What id's sound system was given. */
void S_RawSamples( int samples, int rate, int width, int channels, const byte *data, float volume ) {
	WriteFormatted( "sound", "%d\t%d\t%d\t%d\t%08x", samples, rate, width, channels,
		Crc( data, samples * width * channels ) );
}

void S_Update( void ) { WriteRow( "restart", "" ); }
void S_StopAllSounds( void ) { WriteRow( "stopall", "" ); }
void Con_Close( void ) {}

/* The film clock: each read gives the time and moves it on. */
static int clockTime, clockStep;

int CL_ScaledMilliseconds( void ) {
	int time = clockTime;

	clockTime += clockStep;
	return time;
}

void SCR_AdjustFrom640( float *x, float *y, float *w, float *h ) {
	float xscale = cls.glconfig.vidWidth / 640.0;
	float yscale = cls.glconfig.vidHeight / 480.0;

	*x *= xscale;
	*y *= yscale;
	*w *= xscale;
	*h *= yscale;
}

static void DrawStretchRaw( int x, int y, int w, int h, int columns, int rows, const byte *data, int client,
	qboolean dirty ) {
	WriteFormatted( "drawstretchraw", "%d\t%d\t%d\t%d\t%d\t%d\t%08x\t%d\t%d", x, y, w, h, columns, rows,
		Crc( data, columns * rows * 4 ), client, dirty );
}

static void UploadCinematic( int w, int h, int columns, int rows, const byte *data, int client, qboolean dirty ) {
	WriteFormatted( "uploadcinematic", "%d\t%d\t%d\t%d\t%08x\t%d\t%d", w, h, columns, rows,
		Crc( data, columns * rows * 4 ), client, dirty );
}

/* files.c has the streamed reads, as the Mac's and Linux's: a file is read when it is asked for. */

static void WriteFilm( int handle ) {
	cin_cache *film = &cinTable[handle];

	WriteFormatted( "film", "%d\t%d\t%ld\t%ld", handle, film->status, film->numQuads, film->RoQPlayed );
}

static void WriteCinema( void ) {
	cin_cache *film;
	int handle;

	WriteFormatted( "cinema", "%d\t%d\t%d\t%d", cls.state, CL_handle, currentHandle, cin.currentHandle );
	for ( handle = 0; handle < MAX_VIDEO_HANDLES; handle++ ) {
		film = &cinTable[handle];
		if ( film->fileName[0] ) {
			WriteFormatted( "slot", "%d\t%s\t%d\t%ld\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%u\t%u\t%ld\t%ld", handle,
				film->fileName, film->status, film->numQuads, film->dirty, film->looping, film->holdAtEnd,
				film->playonwalls, film->xpos, film->ypos, film->width, film->height, film->startTime,
				film->lastTime, film->buf ? (long)( film->buf - cin.linbuf ) / 4 : -1L, film->tfps );
		}
	}
}

static void Prepare( void ) {
	if ( cl_inGameVideo ) {
		return;
	}
	/* As CL_Init and Com_Init make them. */
	cl_inGameVideo = Cvar_Get( "r_inGameVideo", "1", CVAR_ARCHIVE );
	com_timescale = Cvar_Get( "timescale", "1", CVAR_CHEAT | CVAR_SYSTEMINFO );
	Cvar_Get( "nextmap", "", CVAR_TEMP );
	Cmd_AddCommand( "cinematic", CL_PlayCinematic_f );
	/* The port's renderers take textures of any size, so id's shrinking of films for small ones never runs. */
	glConfig.maxTextureSize = 2048;
	cls.glconfig.vidWidth = 640;
	cls.glconfig.vidHeight = 480;
	re.DrawStretchRaw = DrawStretchRaw;
	re.UploadCinematic = UploadCinematic;
}

/* film <name> <flags> [<chunks>] */
static void DecodeFilm( int count, char **field ) {
	cin_cache *film;
	int handle, limit, chunks;

	limit = count > 3 ? atoi( field[3] ) : -1;
	handle = CIN_PlayCinematic( field[1], 0, 0, 640, 480, atoi( field[2] ) );
	if ( handle < 0 ) {
		WriteFormatted( "film", "%d", handle );
		return;
	}
	film = &cinTable[handle];
	/* CIN_SetExtents marks the slot dirty; only a frame should. */
	film->dirty = qfalse;
	for ( chunks = 0; chunks != limit && film->status == FMV_PLAY; chunks++ ) {
		currentHandle = handle;
		RoQInterrupt();
		if ( film->status == FMV_LOOPED ) {
			WriteRow( "looped", "" );
			film->status = FMV_PLAY;
		}
		if ( film->dirty ) {
			WriteFormatted( "frame", "%ld\t%d\t%d\t%08x", film->numQuads, film->CIN_WIDTH, film->CIN_HEIGHT,
				Crc( film->buf, film->CIN_WIDTH * film->CIN_HEIGHT * 4 ) );
			film->dirty = qfalse;
		}
	}
	WriteFilm( handle );
	/* As CIN_RunCinematic ends a film; RoQShutdown does nothing for a slot that never drew. */
	currentHandle = handle;
	RoQShutdown();
	if ( film->iFile ) {
		FS_FCloseFile( film->iFile );
		film->iFile = 0;
	}
	film->fileName[0] = 0;
	currentHandle = -1;
}

int RunRoQStep( int count, char **field ) {
	char *verb = field[0];

	if ( !strcmp( verb, "film" ) ) {
		Prepare();
		DecodeFilm( count, field );
		return 1;
	}
	if ( !strcmp( verb, "filmclock" ) ) {
		clockTime = atoi( field[1] );
		clockStep = atoi( field[2] );
		return 1;
	}
	if ( !strcmp( verb, "video" ) ) {
		Prepare();
		cls.glconfig.vidWidth = atoi( field[1] );
		cls.glconfig.vidHeight = atoi( field[2] );
		return 1;
	}
	if ( !strcmp( verb, "cinplay" ) ) {
		Prepare();
		WriteFormatted( "handle", "%d", CIN_PlayCinematic( field[1], atoi( field[2] ), atoi( field[3] ),
			atoi( field[4] ), atoi( field[5] ), atoi( field[6] ) ) );
	} else if ( !strcmp( verb, "cinrun" ) ) {
		WriteFormatted( "status", "%d", CIN_RunCinematic( atoi( field[1] ) ) );
	} else if ( !strcmp( verb, "cinstop" ) ) {
		WriteFormatted( "status", "%d", CIN_StopCinematic( atoi( field[1] ) ) );
	} else if ( !strcmp( verb, "cinextents" ) ) {
		CIN_SetExtents( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ), atoi( field[4] ), atoi( field[5] ) );
	} else if ( !strcmp( verb, "cindraw" ) ) {
		CIN_DrawCinematic( atoi( field[1] ) );
	} else if ( !strcmp( verb, "cinupload" ) ) {
		CIN_UploadCinematic( atoi( field[1] ) );
	} else if ( !strcmp( verb, "screenrun" ) ) {
		SCR_RunCinematic();
	} else if ( !strcmp( verb, "screendraw" ) ) {
		SCR_DrawCinematic();
	} else if ( !strcmp( verb, "screenstop" ) ) {
		SCR_StopCinematic();
	} else if ( !strcmp( verb, "closeall" ) ) {
		CIN_CloseAllVideos();
	} else if ( strcmp( verb, "cinema" ) ) {
		return 0;
	}
	WriteCinema();
	return 1;
}
