/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the sound system of the client capture (snd_public.h), which plays nothing and writes
every call to the call trace (client.c), one line to a call. The port's RecordingSoundSystem answers by the same rules,
which are those of id's registry (snd_dma.c): sounds keep their handles for as long as the program runs, names are
compared case aside, and the first registration into an empty registry is `sound/feedback/hit.wav`, handle 0, as
S_BeginRegistration makes it. A sound whose file can't be read, or whose name starts with `*`, keeps its handle and
answers 0 with id's warning. (id would also refuse a stereo file; the retail game registers none.)
*/
#include "capture.h"

#define MAX_SOUNDS 4096

void WriteCall( const char *format, ... );
void WriteCallWords( const void *data, int size );
void EndCall( void );

/* id's own rules, which client_director.c compiles under these names, and its rows. */
extern int directorEnabled;
void WriteDirector( const char *call, int loops );
void Director_S_StartSound( vec3_t origin, int entity, int channel, sfxHandle_t sound );
void Director_S_StartLocalSound( sfxHandle_t sound, int channel );
void Director_S_StopAllSounds( void );
void Director_S_ClearLoopingSounds( qboolean killAll );
void Director_S_AddLoopingSound( int entity, const vec3_t origin, const vec3_t velocity, sfxHandle_t sound );
void Director_S_AddRealLoopingSound( int entity, const vec3_t origin, const vec3_t velocity, sfxHandle_t sound );
void Director_S_StopLoopingSound( int entity );
void Director_S_Respatialize( int entity, const vec3_t origin, vec3_t axis[3], int inWater );
void Director_S_UpdateEntityPosition( int entity, const vec3_t origin );
void Director_S_Update( void );
void Director_S_DisableSounds( void );
void Director_S_ClearSoundBuffer( void );
void Director_S_BeginRegistration( void );
sfxHandle_t Director_S_RegisterSound( const char *name, qboolean compressed );

/* Hands a call to id's rules when they are on, and writes the channels that changed. */
#define DIRECT( call, label, loops ) \
	if ( directorEnabled ) { \
		call; \
		WriteDirector( label, loops ); \
	}

static char sounds[MAX_SOUNDS][MAX_QPATH];
static int soundCount;

static void WriteOrigin( const float *origin ) {
	if ( origin ) {
		WriteCallWords( origin, sizeof( vec3_t ) );
	} else {
		WriteCall( "\tnone" );
	}
}

void S_Init( void ) {
	WriteCall( "sound\tinit" );
	EndCall();
}

void S_Shutdown( void ) {
	WriteCall( "sound\tshutdown" );
	EndCall();
}

void S_StartSound( vec3_t origin, int entity, int channel, sfxHandle_t sound ) {
	WriteCall( "sound\tstart" );
	WriteOrigin( origin );
	WriteCall( "\t%d\t%d\t%d", entity, channel, sound );
	EndCall();
	DIRECT( Director_S_StartSound( origin, entity, channel, sound ), "start", 0 )
}

void S_StartLocalSound( sfxHandle_t sound, int channel ) {
	WriteCall( "sound\tstartlocal\t%d\t%d", sound, channel );
	EndCall();
	DIRECT( Director_S_StartLocalSound( sound, channel ), "startlocal", 0 )
}

void S_StartBackgroundTrack( const char *intro, const char *loop ) {
	WriteCall( "sound\tstartbackground\t%s\t%s", intro, loop );
	EndCall();
}

void S_StopBackgroundTrack( void ) {
	WriteCall( "sound\tstopbackground" );
	EndCall();
}

void S_RawSamples( int samples, int rate, int width, int channels, const byte *data, float volume ) {
	WriteCall( "sound\trawsamples\t%d\t%d\t%d\t%d\t%08x\t%08x", samples, rate, width, channels,
		Checksum( data, samples * width * channels ), *(unsigned *)&volume );
	EndCall();
}

void S_StopAllSounds( void ) {
	WriteCall( "sound\tstopall" );
	EndCall();
	DIRECT( Director_S_StopAllSounds(), "stopall", 0 )
}

void S_ClearLoopingSounds( qboolean killAll ) {
	WriteCall( "sound\tclearloops\t%d", killAll );
	EndCall();
	DIRECT( Director_S_ClearLoopingSounds( killAll ), "clearloops", 0 )
}

static void AddLoop( const char *label, int entity, const vec3_t origin, const vec3_t velocity, sfxHandle_t sound ) {
	WriteCall( "sound\t%s\t%d", label, entity );
	WriteCallWords( origin, sizeof( vec3_t ) );
	WriteCallWords( velocity, sizeof( vec3_t ) );
	WriteCall( "\t%d", sound );
	EndCall();
}

void S_AddLoopingSound( int entity, const vec3_t origin, const vec3_t velocity, sfxHandle_t sound ) {
	AddLoop( "addloop", entity, origin, velocity, sound );
	DIRECT( Director_S_AddLoopingSound( entity, origin, velocity, sound ), "addloop", 0 )
}

void S_AddRealLoopingSound( int entity, const vec3_t origin, const vec3_t velocity, sfxHandle_t sound ) {
	AddLoop( "addrealloop", entity, origin, velocity, sound );
	DIRECT( Director_S_AddRealLoopingSound( entity, origin, velocity, sound ), "addrealloop", 0 )
}

void S_StopLoopingSound( int entity ) {
	WriteCall( "sound\tstoploop\t%d", entity );
	EndCall();
	DIRECT( Director_S_StopLoopingSound( entity ), "stoploop", 0 )
}

void S_Respatialize( int entity, const vec3_t origin, vec3_t axis[3], int inWater ) {
	WriteCall( "sound\trespatialize\t%d", entity );
	WriteCallWords( origin, sizeof( vec3_t ) );
	WriteCallWords( axis, 3 * sizeof( vec3_t ) );
	WriteCall( "\t%d", inWater );
	EndCall();
	DIRECT( Director_S_Respatialize( entity, origin, axis, inWater ), "respatialize", 1 )
}

void S_UpdateEntityPosition( int entity, const vec3_t origin ) {
	WriteCall( "sound\tentityposition\t%d", entity );
	WriteCallWords( origin, sizeof( vec3_t ) );
	EndCall();
	DIRECT( Director_S_UpdateEntityPosition( entity, origin ), "entityposition", 0 )
}

void S_Update( void ) {
	WriteCall( "sound\tupdate" );
	EndCall();
	DIRECT( Director_S_Update(), "update", 0 )
}

void S_DisableSounds( void ) {
	WriteCall( "sound\tdisable" );
	EndCall();
	DIRECT( Director_S_DisableSounds(), "disable", 0 )
}

void S_ClearSoundBuffer( void ) {
	WriteCall( "sound\tclearbuffer" );
	EndCall();
	DIRECT( Director_S_ClearSoundBuffer(), "clearbuffer", 0 )
}

static char found[MAX_SOUNDS];

/* S_FindName and S_memoryLoad: the sound's handle, and whether its file was read. */
static sfxHandle_t Register( const char *name ) {
	int index;

	for ( index = 0; index < soundCount; index++ ) {
		if ( !Q_stricmp( sounds[index], name ) ) {
			return index;
		}
	}
	if ( !name[0] ) {
		Com_Error( ERR_FATAL, "S_FindName: empty name\n" );
	}
	Q_strncpyz( sounds[soundCount], name, MAX_QPATH );
	found[soundCount] = name[0] != '*' && FS_ReadFile( name, NULL ) > 0;
	return soundCount++;
}

void S_BeginRegistration( void ) {
	WriteCall( "sound\tbeginregistration" );
	EndCall();
	if ( !soundCount ) {
		Register( "sound/feedback/hit.wav" );
	}
	DIRECT( Director_S_BeginRegistration(), "beginregistration", 0 )
}

/* S_RegisterSound. */
sfxHandle_t S_RegisterSound( const char *name, qboolean compressed ) {
	sfxHandle_t handle = 0;

	WriteCall( "sound\tregister\t%s\t%d", name, compressed );
	EndCall();
	DIRECT( Director_S_RegisterSound( name, compressed ), "register", 0 )
	if ( strlen( name ) >= MAX_QPATH ) {
		Com_Printf( "Sound name exceeds MAX_QPATH\n" );
		return 0;
	}
	handle = Register( name );
	if ( !found[handle] ) {
		Com_Printf( S_COLOR_YELLOW "WARNING: could not find %s - using default\n", sounds[handle] );
		return 0;
	}
	return handle;
}
