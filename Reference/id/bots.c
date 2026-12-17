/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs that set up id's bot library (botlib/*.c) and give it a world.

The library reaches the engine only through botlib_import_t. Here that is id's collision code on the map that
collision.c's `loadmap` loaded, with no entities: a trace hits only the world, as SV_Trace does when nothing is
linked (sv_bot.c). Files come from id's files.c, memory from the C library. The library's `rand` is the Windows C
library's generator (Sq3_BotRandom), as for the noise table (DIFFERENCES.md), seeded by `botrandom`.

    botrandom <seed>            seeds the library's rand
    botvar <name> <value>       BotLibVarSet
    botsetup                    GetBotLibAPI and BotLibSetup
    botmap <name>               BotLibLoadMap, with sv_mapChecksum set from the map `loadmap maps/<name>.bsp` loaded
    botframe <time>             BotLibStartFrame
    botshutdown                 BotLibShutdown

The subjects' own verbs are in bots_script.c (the script reader and precompiler), bots_navigation.c (the AAS) and
bots_ai.c (the AI); bots_goals.c has the goals, movement and weapons. A float is written as its bits in
hexadecimal.
*/
#include "capture.h"
#include "qcommon/cm_local.h"
#include "bots.h"

botlib_export_t *botExport;

static unsigned botSeed;

/* The Windows C library's rand: id's Windows build, the one most players ran. */
int Sq3_BotRandom( void ) {
	botSeed = botSeed * 214013 + 2531011;
	return ( botSeed >> 16 ) & 0x7fff;
}

void WriteFloatBits( const float *values, int count ) {
	int index;

	for ( index = 0; index < count; index++ ) {
		fprintf( trace, "%s%08x", index ? " " : "", *(const unsigned int *)&values[index] );
	}
}

static void QDECL Print( int type, char *fmt, ... ) {
	static const char *const prefixes[] = { "", "", S_COLOR_YELLOW "Warning: ", S_COLOR_RED "Error: ",
		S_COLOR_RED "Fatal: ", S_COLOR_RED "Exit: " };
	char text[4096];
	va_list arguments;

	va_start( arguments, fmt );
	Q_vsnprintf( text, sizeof( text ), fmt, arguments );
	va_end( arguments );
	if ( type < 1 || type > 5 ) {
		Com_Printf( "unknown print type\n" );
	} else if ( type == 5 ) {
		Com_Error( ERR_DROP, "%s%s", prefixes[type], text );
	} else {
		Com_Printf( "%s%s", prefixes[type], text );
	}
}

static void CopyTrace( bsp_trace_t *bsptrace, const trace_t *result ) {
	memset( bsptrace, 0, sizeof( *bsptrace ) );
	bsptrace->allsolid = result->allsolid;
	bsptrace->startsolid = result->startsolid;
	bsptrace->fraction = result->fraction;
	VectorCopy( result->endpos, bsptrace->endpos );
	bsptrace->plane.dist = result->plane.dist;
	VectorCopy( result->plane.normal, bsptrace->plane.normal );
	bsptrace->plane.signbits = result->plane.signbits;
	bsptrace->plane.type = result->plane.type;
	bsptrace->surface.value = result->surfaceFlags;
	bsptrace->ent = result->entityNum;
}

/* SV_Trace with nothing linked: the world, then the entity number it sets. */
static void Trace( bsp_trace_t *bsptrace, vec3_t start, vec3_t mins, vec3_t maxs, vec3_t end, int passent,
	int contentmask ) {
	trace_t result;

	CM_BoxTrace( &result, start, end, mins ? mins : vec3_origin, maxs ? maxs : vec3_origin, 0, contentmask,
		qfalse );
	result.entityNum = result.fraction != 1.0 ? ENTITYNUM_WORLD : ENTITYNUM_NONE;
	CopyTrace( bsptrace, &result );
}

/* SV_ClipToEntity of an entity that isn't linked: nothing is hit. */
static void EntityTrace( bsp_trace_t *bsptrace, vec3_t start, vec3_t mins, vec3_t maxs, vec3_t end, int entnum,
	int contentmask ) {
	trace_t result;

	memset( &result, 0, sizeof( result ) );
	result.fraction = 1;
	VectorCopy( end, result.endpos );
	result.entityNum = ENTITYNUM_NONE;
	CopyTrace( bsptrace, &result );
}

static int PointContents( vec3_t point ) { return CM_PointContents( point, 0 ); }

/* SV_inPVS. */
static int InPVS( vec3_t p1, vec3_t p2 ) {
	int leafnum = CM_PointLeafnum( p1 ), cluster = CM_LeafCluster( leafnum ), area1 = CM_LeafArea( leafnum ), area2;
	byte *mask = CM_ClusterPVS( cluster );

	leafnum = CM_PointLeafnum( p2 );
	cluster = CM_LeafCluster( leafnum );
	area2 = CM_LeafArea( leafnum );
	if ( mask && !( mask[cluster >> 3] & ( 1 << ( cluster & 7 ) ) ) ) {
		return qfalse;
	}
	return CM_AreasConnected( area1, area2 );
}

static char *EntityData( void ) { return CM_EntityString(); }

/* BotImport_BSPModelMinsMaxsOrigin (sv_bot.c). */
static void ModelBounds( int modelnum, vec3_t angles, vec3_t outmins, vec3_t outmaxs, vec3_t origin ) {
	vec3_t mins, maxs;
	float max;
	int index;

	CM_ModelBounds( CM_InlineModel( modelnum ), mins, maxs );
	if ( angles[0] || angles[1] || angles[2] ) {
		max = RadiusFromBounds( mins, maxs );
		for ( index = 0; index < 3; index++ ) {
			mins[index] = -max;
			maxs[index] = max;
		}
	}
	if ( outmins ) VectorCopy( mins, outmins );
	if ( outmaxs ) VectorCopy( maxs, outmaxs );
	if ( origin ) VectorClear( origin );
}

/* A bot's command becomes a row, as the server would run it for that client. */
static void ClientCommand( int client, char *command ) {
	char label[32];

	Com_sprintf( label, sizeof( label ), "command %d", client );
	WriteRow( label, command );
}

static void *GetMemory( int size ) { return calloc( 1, size ); }
static void FreeMemory( void *memory ) { free( memory ); }
static int AvailableMemory( void ) { return 16 << 20; }
static int DebugLineCreate( void ) { return 0; }
static void DebugLineDelete( int line ) {}
static void DebugLineShow( int line, vec3_t start, vec3_t end, int color ) {}
static int DebugPolygonCreate( int color, int numPoints, vec3_t *points ) { return 0; }
static void DebugPolygonDelete( int id ) {}

void SetUpBotImports( void ) {
	botlib_import_t imports;

	memset( &imports, 0, sizeof( imports ) );
	imports.Print = Print;
	imports.Trace = Trace;
	imports.EntityTrace = EntityTrace;
	imports.PointContents = PointContents;
	imports.inPVS = InPVS;
	imports.BSPEntityData = EntityData;
	imports.BSPModelMinsMaxsOrigin = ModelBounds;
	imports.BotClientCommand = ClientCommand;
	imports.GetMemory = GetMemory;
	imports.FreeMemory = FreeMemory;
	imports.AvailableMemory = AvailableMemory;
	imports.HunkAlloc = GetMemory;
	imports.FS_FOpenFile = FS_FOpenFileByMode;
	imports.FS_Read = FS_Read2;
	imports.FS_Write = FS_Write;
	imports.FS_FCloseFile = FS_FCloseFile;
	imports.FS_Seek = FS_Seek;
	imports.DebugLineCreate = DebugLineCreate;
	imports.DebugLineDelete = DebugLineDelete;
	imports.DebugLineShow = DebugLineShow;
	imports.DebugPolygonCreate = DebugPolygonCreate;
	imports.DebugPolygonDelete = DebugPolygonDelete;
	botExport = (botlib_export_t *)GetBotLibAPI( BOTLIB_API_VERSION, &imports );
}

int RunBotStep( int count, char **field ) {
	char text[16];
	int checksum;

	if ( !strcmp( field[0], "botrandom" ) ) {
		botSeed = (unsigned)strtoul( field[1], NULL, 10 );
	} else if ( !strcmp( field[0], "botvar" ) ) {
		if ( !botExport ) {
			SetUpBotImports();
		}
		botExport->BotLibVarSet( field[1], field[2] );
	} else if ( !strcmp( field[0], "botsetup" ) ) {
		if ( !botExport ) {
			SetUpBotImports();
		}
		Com_sprintf( text, sizeof( text ), "%d", botExport->BotLibSetup() );
		WriteRow( "setup", text );
	} else if ( !strcmp( field[0], "botmap" ) ) {
		/* The map loaded by `loadmap` is still loaded, so this only gives its checksum. */
		CM_LoadMap( va( "maps/%s.bsp", field[1] ), qfalse, &checksum );
		Com_sprintf( text, sizeof( text ), "%i", checksum );
		botExport->BotLibVarSet( "sv_mapChecksum", text );
		Com_sprintf( text, sizeof( text ), "%d", botExport->BotLibLoadMap( field[1] ) );
		WriteRow( "loadmap", text );
	} else if ( !strcmp( field[0], "botframe" ) ) {
		Com_sprintf( text, sizeof( text ), "%d", botExport->BotLibStartFrame( (float)atof( field[1] ) ) );
		WriteRow( "frame", text );
	} else if ( !strcmp( field[0], "botshutdown" ) ) {
		Com_sprintf( text, sizeof( text ), "%d", botExport->BotLibShutdown() );
		WriteRow( "shutdown", text );
	} else {
		return RunBotScriptStep( count, field ) || RunBotNavigationStep( count, field ) || RunBotRoutingStep( count, field )
			|| RunBotMovementStep( count, field ) || RunBotAIStep( count, field ) || RunBotChatStep( count, field )
			|| RunBotWeightStep( count, field ) || RunBotReachabilityStep( count, field ) || RunBotGoalStep( count, field );
	}
	return 1;
}
