/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the engine as id's renderer files see it, and the choice of asset verbs.
*/
#include "assets.h"

trGlobals_t tr;
glconfig_t glConfig;
refimport_t ri;
/* tess is tr_shade.c's, which assets_stages.c includes. */
backEndState_t backEnd;
char filmName[MAX_QPATH];

extern jmp_buf abortframe;

void QDECL WriteFormatted( const char *label, const char *format, ... ) {
	static char text[100000];
	va_list arguments;

	va_start( arguments, format );
	vsnprintf( text, sizeof( text ), format, arguments );
	va_end( arguments );
	WriteRow( label, text );
}

unsigned Bits( float value ) {
	unsigned bits;

	memcpy( &bits, &value, 4 );
	return bits;
}

/* Messages that the player sees without "developer 1". */
static void QDECL Print( int level, const char *format, ... ) {
	char text[4096];
	va_list arguments;

	va_start( arguments, format );
	vsnprintf( text, sizeof( text ), format, arguments );
	va_end( arguments );
	if ( level != PRINT_DEVELOPER ) {
		Com_Printf( "%s", text );
	}
}

static void QDECL Error( int level, const char *format, ... ) {
	char text[4096];
	va_list arguments;

	va_start( arguments, format );
	vsnprintf( text, sizeof( text ), format, arguments );
	va_end( arguments );
	WriteRow( "error", text );
	longjmp( abortframe, 1 );
}

/*
Every block has 16 zero bytes past its end: id's R_StitchPatches reads one error past a grid's last
(Reference/DIFFERENCES.md), and the capture reads zeros there, as the port does.
*/
static void *Allocate( int size, ha_pref preference ) { return calloc( 1, size + 16 ); }
static void *AllocateTemporary( int size ) { return calloc( 1, size + 16 ); }
static void Free( void *memory ) { free( memory ); }

static int PlayFilm( const char *name, int x, int y, int width, int height, int flags ) {
	Q_strncpyz( filmName, name, sizeof( filmName ) );
	return 0;
}

void R_SyncRenderThread( void ) {}

void PrepareRenderer( void ) {
	static int isPrepared;
	int index;

	if ( isPrepared ) {
		return;
	}
	isPrepared = 1;
	ri.Printf = Print;
	ri.Error = Error;
	ri.Hunk_Alloc = Allocate;
	ri.Hunk_AllocateTempMemory = AllocateTemporary;
	ri.Hunk_FreeTempMemory = Free;
	ri.Malloc = AllocateTemporary;
	ri.Free = Free;
	ri.FS_ReadFile = FS_ReadFile;
	ri.FS_FreeFile = FS_FreeFile;
	ri.FS_ListFiles = FS_ListFiles;
	ri.FS_FreeFileList = FS_FreeFileList;
	ri.CIN_PlayCinematic = PlayFilm;
	/* R_Init, tr_init.c */
	for ( index = 0; index < FUNCTABLE_SIZE; index++ ) {
		tr.sinTable[index] = sin( DEG2RAD( index * 360.0f / ( ( float ) ( FUNCTABLE_SIZE - 1 ) ) ) );
	}
	tr.numModels = 1;
	tr.numSkins = 1;
}

int RunAssetStep( int count, char **field ) {
	PrepareRenderer();
	return RunMaterialStep( count, field ) || RunImageStep( count, field ) || RunModelStep( count, field )
		|| RunSoundStep( count, field ) || RunTextureStep( count, field ) || RunShaderStep( count, field )
		|| RunStageStep( count, field ) || RunDeformStep( count, field ) || RunSkyStep( count, field ) || RunFogStep( count, field ) || RunPortalStep( count, field ) || RunFlareStep( count, field ) || RunRenderWorldStep( count, field )
		|| RunRoQStep( count, field );
}
