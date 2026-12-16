/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's own sound rules (snd_dma.c, snd_mem.c) beside the recording sound system of the
client capture. When a script turns them on (`sounddirector`), client_sound.c hands every sound call to them as well,
and after each call the channel table is written as `director` rows: a row for each playing channel that changed,
and the loop channels after each respatialisation; a `clock` row comes first whenever the client's time has moved
since the last call, and holds for the call before it. The port's SoundDirector (T12.2) writes the same rows for the
same calls.

What the mixer read from the machine is made up here, as the Mac's sound card gave it: a stereo buffer of 65,536
samples at 22,050 Hz, taken in chunks of 8,192 samples (macosx_snddma.m), whose position is the chunks played by the
client's time (`cls.realtime`). The engine's millisecond clock is the client's time too. Nothing is mixed: painting
only moves the painted time on, and music is left to its own capture.
*/
/* id's client.h and snd_local.h have no include guards, so snd_dma.c brings them in, and capture.h is not used. */

#define S_Init Director_S_Init
#define S_Shutdown Director_S_Shutdown
#define S_StartSound Director_S_StartSound
#define S_StartLocalSound Director_S_StartLocalSound
#define S_StartBackgroundTrack Director_S_StartBackgroundTrack
#define S_StopBackgroundTrack Director_S_StopBackgroundTrack
#define S_RawSamples Director_S_RawSamples
#define S_StopAllSounds Director_S_StopAllSounds
#define S_ClearLoopingSounds Director_S_ClearLoopingSounds
#define S_AddLoopingSound Director_S_AddLoopingSound
#define S_AddRealLoopingSound Director_S_AddRealLoopingSound
#define S_StopLoopingSound Director_S_StopLoopingSound
#define S_Respatialize Director_S_Respatialize
#define S_UpdateEntityPosition Director_S_UpdateEntityPosition
#define S_Update Director_S_Update
#define S_DisableSounds Director_S_DisableSounds
#define S_BeginRegistration Director_S_BeginRegistration
#define S_RegisterSound Director_S_RegisterSound
#define S_ClearSoundBuffer Director_S_ClearSoundBuffer
#define S_DisplayFreeMemory Director_S_DisplayFreeMemory

/* The engine's clock is the client's, and music is not streamed here. */
#define Com_Milliseconds DirectorMilliseconds
#define Sys_BeginStreamedFile DirectorBeginStreamedFile
#define Sys_EndStreamedFile DirectorEndStreamedFile
#define Sys_StreamedRead DirectorStreamedRead

#include "client/snd_dma.c"

void WriteRow( const char *label, const char *text );

int DirectorMilliseconds( void ) {
	return cls.realtime;
}

void DirectorBeginStreamedFile( fileHandle_t file, int readAhead ) {
}

void DirectorEndStreamedFile( fileHandle_t file ) {
}

int DirectorStreamedRead( void *buffer, int size, int count, fileHandle_t file ) {
	return 0;
}

#define DIRECTOR_BUFFER_SAMPLES 65536
#define DIRECTOR_CHUNK 8192

static short directorBuffer[DIRECTOR_BUFFER_SAMPLES];
static char channelRows[MAX_CHANNELS][256];
static int directorClock = -1;
int directorEnabled;

/* macosx_snddma.m's buffer, without a device. */
qboolean SNDDMA_Init( void ) {
	dma.channels = 2;
	dma.samples = DIRECTOR_BUFFER_SAMPLES;
	dma.submission_chunk = DIRECTOR_CHUNK;
	dma.samplebits = 16;
	dma.speed = 22050;
	dma.buffer = (byte *)directorBuffer;
	return qtrue;
}

/* The chunks the card has played by the client's time: 44,100 samples a second, both channels counted. */
int SNDDMA_GetDMAPos( void ) {
	long long played = (long long)cls.realtime * 441 / 10;

	return (int)( played / DIRECTOR_CHUNK * DIRECTOR_CHUNK );
}

void SNDDMA_Shutdown( void ) {
}

void SNDDMA_BeginPainting( void ) {
}

void SNDDMA_Submit( void ) {
}

/* The platform's memset for the mixer's buffer (win32_snddma.c). */
void Snd_Memset( void *dest, const int value, const size_t count ) {
	memset( dest, value, count );
}

/* Painting only moves the painted time on (snd_mix.c). */
void S_PaintChannels( int endtime ) {
	s_paintedtime = endtime;
}

/* Registration never compresses: S_RegisterSound clears the flag. */
void S_AdpcmEncodeSound( sfx_t *sfx, short *samples ) {
}

/* Writes a channel's state as the port's SoundDirector writes it. */
static void ChannelRow( const channel_t *channel, char *row, int size ) {
	if ( !channel->thesfx ) {
		Q_strncpyz( row, "free", size );
		return;
	}
	Com_sprintf( row, size, "%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d", (int)( channel->thesfx - s_knownSfx ), channel->entnum,
		channel->entchannel, channel->allocTime, channel->startSample, channel->leftvol, channel->rightvol,
		channel->fixed_origin );
}

/* Writes a row for each playing channel that changed since the last call, and the loop channels if asked. */
void WriteDirector( const char *call, int loops ) {
	char row[256], text[1024];
	int index;

	if ( cls.realtime != directorClock ) {
		directorClock = cls.realtime;
		Com_sprintf( text, sizeof( text ), "%d", directorClock );
		WriteRow( "clock", text );
	}
	for ( index = 0; index < MAX_CHANNELS; index++ ) {
		ChannelRow( &s_channels[index], row, sizeof( row ) );
		if ( strcmp( row, channelRows[index] ) ) {
			Q_strncpyz( channelRows[index], row, sizeof( channelRows[index] ) );
			Com_sprintf( text, sizeof( text ), "%s\t%d\t%s", call, index, row );
			WriteRow( "director", text );
		}
	}
	if ( !loops ) {
		return;
	}
	Com_sprintf( text, sizeof( text ), "%s\tloops\t%d", call, numLoopChannels );
	WriteRow( "director", text );
	for ( index = 0; index < numLoopChannels; index++ ) {
		Com_sprintf( text, sizeof( text ), "%s\tloop\t%d\t%d\t%d\t%d\t%d\t%08x\t%08x", call, index,
			(int)( loop_channels[index].thesfx - s_knownSfx ), loop_channels[index].leftvol,
			loop_channels[index].rightvol, loop_channels[index].doppler,
			*(unsigned *)&loop_channels[index].dopplerScale, *(unsigned *)&loop_channels[index].oldDopplerScale );
		WriteRow( "director", text );
	}
}

/* Starts id's sound system for the director rows (S_Init without its commands and its report). */
void StartDirector( void ) {
	int index;

	if ( (char *)&loop_channels[0] != (char *)&s_channels[MAX_CHANNELS] ) {
		Com_Error( ERR_FATAL, "loop_channels does not follow s_channels" );
	}
	s_volume = Cvar_Get( "s_volume", "0.8", CVAR_ARCHIVE );
	s_musicVolume = Cvar_Get( "s_musicvolume", "0.25", CVAR_ARCHIVE );
	s_separation = Cvar_Get( "s_separation", "0.5", CVAR_ARCHIVE );
	s_doppler = Cvar_Get( "s_doppler", "1", CVAR_ARCHIVE );
	s_khz = Cvar_Get( "s_khz", "22", CVAR_ARCHIVE );
	s_mixahead = Cvar_Get( "s_mixahead", "0.2", CVAR_ARCHIVE );
	s_mixPreStep = Cvar_Get( "s_mixPreStep", "0.05", CVAR_ARCHIVE );
	s_show = Cvar_Get( "s_show", "0", CVAR_CHEAT );
	s_testsound = Cvar_Get( "s_testsound", "0", CVAR_CHEAT );
	SNDDMA_Init();
	s_soundStarted = 1;
	s_soundMuted = 1;
	Director_S_StopAllSounds();
	for ( index = 0; index < MAX_CHANNELS; index++ ) {
		ChannelRow( &s_channels[index], channelRows[index], sizeof( channelRows[index] ) );
	}
	directorEnabled = 1;
}
