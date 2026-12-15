/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's file system (files.c, unzip.c).

Only the second capture program links this file with files.c; the first stands in for the file system
(main.c). It runs in a private folder, which idcapture.py fills from the script's "pak" and "loose" steps
before it starts.
*/
#include "capture.h"
#include <dirent.h>

#define MAX_LISTINGS 64

extern void FS_PureServerSetLoadedPaks( const char *sums, const char *names );
extern void Sys_SetDefaultHomePath( const char *path );
extern void Cvar_Set( const char *name, const char *value );

static fileHandle_t handles[MAX_FILE_HANDLES];
static int isInitialised;

/* Folder contents in byte order without "." and "..": readdir's own order differs between volumes. */
static struct { DIR *folder; struct dirent **entries; int count, next; } listings[MAX_LISTINGS];

static int IsShown( const struct dirent *entry ) {
	return strcmp( entry->d_name, "." ) && strcmp( entry->d_name, ".." );
}

static int CompareNames( const struct dirent **left, const struct dirent **right ) {
	return strcmp( ( *left )->d_name, ( *right )->d_name );
}

DIR *Sq3_OpenFolder( const char *path ) {
	int index;
	DIR *folder = opendir( path );

	for ( index = 0; folder && index < MAX_LISTINGS; index++ ) {
		if ( !listings[index].folder ) {
			listings[index].folder = folder;
			listings[index].next = 0;
			listings[index].count = scandir( path, &listings[index].entries, IsShown, CompareNames );
			return folder;
		}
	}
	return NULL;
}

struct dirent *Sq3_ReadFolder( DIR *folder ) {
	int index;

	for ( index = 0; index < MAX_LISTINGS; index++ ) {
		if ( listings[index].folder == folder && listings[index].next < listings[index].count ) {
			return listings[index].entries[listings[index].next++];
		}
	}
	return NULL;
}

int Sq3_CloseFolder( DIR *folder ) {
	int index;

	for ( index = 0; index < MAX_LISTINGS; index++ ) {
		if ( listings[index].folder == folder ) {
			listings[index].folder = NULL;
		}
	}
	return closedir( folder );
}

/* What files.c asks of the platform and the client. */
#ifndef SQ3_CLIENT
void S_ClearSoundBuffer( void ) {}
#endif
void Sys_BeginStreamedFile( fileHandle_t file, int readAhead ) {}
void Sys_EndStreamedFile( fileHandle_t file ) {}
int Sys_StreamedRead( void *buffer, int size, int count, fileHandle_t file ) { return FS_Read( buffer, size * count, file ); }
void Sys_StreamSeek( fileHandle_t file, int offset, int origin ) { FS_Seek( file, offset, origin ); }

static void WriteNumber( const char *label, int number ) {
	char text[16];

	sprintf( text, "%d", number );
	WriteRow( label, text );
}

/* A row with the size, the checksum and, when it is short, the text of some bytes. */
static void WriteContents( const char *label, const byte *bytes, int count ) {
	char text[128];

	sprintf( text, "%d %08x ", count, (unsigned)Com_BlockChecksum( (void *)bytes, count ) );
	if ( count < 64 ) {
		strncat( text, (const char *)bytes, count );
	}
	WriteRow( label, text );
}

static void ReadWholeFile( const char *path ) {
	byte *bytes;
	int count = FS_ReadFile( path, (void **)&bytes );

	if ( !bytes ) {
		WriteNumber( "missing", count );
		return;
	}
	WriteContents( "contents", bytes, count );
	FS_FreeFile( bytes );
}

static void WriteFileList( const char *path, const char *extension ) {
	int count, index;
	char **names = FS_ListFiles( path, extension, &count );

	for ( index = 0; index < count; index++ ) {
		WriteRow( "name", names[index] );
	}
	WriteNumber( "count", count );
	FS_FreeFileList( names );
}

static void WriteMods( void ) {
	static char list[4096];
	char *cursor = list;
	int count = FS_GetModList( list, sizeof( list ) );

	while ( count-- ) {
		WriteRow( "folder", cursor );
		cursor += strlen( cursor ) + 1;
		WriteRow( "title", cursor );
		cursor += strlen( cursor ) + 1;
	}
}

static void WritePureStrings( void ) {
	WriteRow( "loaded", FS_LoadedPakChecksums() );
	WriteRow( "loadednames", FS_LoadedPakNames() );
	WriteRow( "loadedpure", FS_LoadedPakPureChecksums() );
	WriteRow( "referenced", FS_ReferencedPakChecksums() );
	WriteRow( "referencednames", FS_ReferencedPakNames() );
	WriteRow( "referencedpure", FS_ReferencedPakPureChecksums() );
	WriteRow( "game", FS_GamePureChecksum() );
}

static int RunHandleStep( char **field ) {
	static byte buffer[1 << 20];
	int slot = atoi( field[1] ), result;

	if ( !strcmp( field[0], "open" ) ) {
		WriteNumber( "length", FS_FOpenFileByMode( field[2], &handles[slot], (fsMode_t)atoi( field[3] ) ) );
		WriteRow( "handle", handles[slot] ? "open" : "none" );
	} else if ( !strcmp( field[0], "readsome" ) ) {
		result = FS_Read2( buffer, atoi( field[2] ), handles[slot] );
		WriteContents( "bytes", buffer, result );
	} else if ( !strcmp( field[0], "writesome" ) ) {
		WriteNumber( "written", FS_Write( field[2], strlen( field[2] ), handles[slot] ) );
	} else if ( !strcmp( field[0], "seek" ) ) {
		WriteNumber( "seek", FS_Seek( handles[slot], atoi( field[2] ), atoi( field[3] ) ) );
	} else if ( !strcmp( field[0], "tell" ) ) {
		WriteNumber( "position", FS_FTell( handles[slot] ) );
	} else if ( !strcmp( field[0], "close" ) ) {
		FS_FCloseFile( handles[slot] );
	} else {
		return 0;
	}
	return 1;
}

int RunFileStep( int count, char **field ) {
	int checksum = 0, result;

	if ( !isInitialised ) {
		Sys_SetDefaultHomePath( "home" );
		isInitialised = 1;
	}
	if ( !strcmp( field[0], "pak" ) || !strcmp( field[0], "loose" ) ) {
		return 1;	/* Made by idcapture.py. */
	} else if ( !strcmp( field[0], "mount" ) ) {
		FS_InitFilesystem();
	} else if ( !strcmp( field[0], "remount" ) ) {
		WriteRow( "restarted", FS_ConditionalRestart( atoi( field[1] ) ) ? "yes" : "no" );
	} else if ( !strcmp( field[0], "read" ) ) {
		ReadWholeFile( field[1] );
	} else if ( !strcmp( field[0], "exists" ) ) {
		WriteRow( "exists", FS_FOpenFileRead( field[1], NULL, qfalse ) ? "yes" : "no" );
	} else if ( !strcmp( field[0], "written" ) ) {
		WriteRow( "exists", FS_FileExists( field[1] ) ? "yes" : "no" );
	} else if ( !strcmp( field[0], "save" ) ) {
		FS_WriteFile( field[1], field[2], strlen( field[2] ) );
	} else if ( !strcmp( field[0], "inpak" ) ) {
		result = FS_FileIsInPAK( field[1], &checksum );
		WriteNumber( "inpak", result == 1 ? checksum : -1 );
	} else if ( !strcmp( field[0], "list" ) ) {
		WriteFileList( field[1], field[2] );
	} else if ( !strcmp( field[0], "mods" ) ) {
		WriteMods();
	} else if ( !strcmp( field[0], "pure" ) ) {
		WritePureStrings();
	} else if ( !strcmp( field[0], "allow" ) ) {
		FS_PureServerSetLoadedPaks( field[1], "" );
	} else if ( !strcmp( field[0], "unreference" ) ) {
		FS_ClearPakReferences( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "idpak" ) ) {
		WriteRow( "idpak", FS_idPak( field[1], field[2] ) ? "yes" : "no" );
	} else {
		return RunHandleStep( field );
	}
	return 1;
}
