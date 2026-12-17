/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the area awareness system (be_aas_file.c, be_aas_main.c,
be_aas_sample.c, be_aas_entity.c, be_aas_bspq3.c). Design-doc chunks 14.2 and 14.3.

These verbs call the AAS directly, below BotLibSetup and BotLibLoadMap, so that no goal or weapon code runs: those
are later chunks. `botvar` (bots.c) must come first, because it hands the library its imports.

    aassetup                         AAS_Setup
    aasload <map> [checksum]         AAS_LoadMap, with sv_mapChecksum the checksum given or the loaded BSP's
    aaslumps                         the counts of a loaded file and a CRC-32 of each lump's fields
    aasdump <lump>                   every record of a lump, for the small made-up files
    aasframe <time>                  AAS_StartFrame, with the AAS marked initialized: routing is chunk 14.4
    aaspoints <seed> <count>         AAS_PointAreaNum, AAS_PointPresenceType, AAS_AreaCluster, AAS_AreaGroundFace
    aastraces <seed> <count> <presence> <passent>   AAS_TraceClientBBox and AAS_TraceEndFace
    aasareas <seed> <count> <max>    AAS_TraceAreas with its points
    aasboxes <seed> <count>          AAS_BBoxAreas
    aasinfo <seed> <count>           AAS_AreaInfo, AAS_AreaPresenceType
    aasfaces <seed> <count>          AAS_PointInsideFace, AAS_BoxOriginDistanceFromPlane
    aasentities <seed> <count> <max> AAS_UpdateEntity at random, then every area's entities and the free links
    aasentity <number>               an entity's information, AAS_NextEntity, AAS_NearestEntity and movers
    aasepairs                        every BSP entity's keys, read as text, vectors, floats and integers
    aasshutdown                      AAS_Shutdown

Points are drawn from id's own Q_rand, as collision.c draws them; the Swift test draws the same
(AASQueries.swift). Keep the order of the draws the same in both. Floats are written as their bits in hexadecimal.
*/
#include "capture.h"
#include "bots.h"
#include "botlib/l_libvar.h"
#include "botlib/aasfile.h"
#include "game/be_aas.h"
#include "botlib/be_aas_def.h"

extern aas_t aasworld;

/* Functions of the files under test that their headers keep to the AAS's own files (AASINTERN). */
int AAS_Setup( void );
void AAS_Shutdown( void );
int AAS_LoadMap( const char *mapname );
int AAS_StartFrame( float time );
aas_face_t *AAS_AreaGroundFace( int areanum, vec3_t point );
aas_face_t *AAS_TraceEndFace( aas_trace_t *trace );
vec_t AAS_BoxOriginDistanceFromPlane( vec3_t normal, vec3_t mins, vec3_t maxs, int side );
int AAS_UpdateEntity( int entnum, bot_entitystate_t *state );
int AAS_NearestEntity( vec3_t origin, int modelindex );
int AAS_BSPEntityInRange( int ent );

static int seed;

static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static void Bits( const float *values, int count ) { WriteFloatBits( values, count ); }

/* The box around every area but the dummy, which the points are drawn in, 64 units larger each way. */
static void WorldBox( vec3_t mins, vec3_t maxs ) {
	int index;

	VectorSet( mins, 0, 0, 0 );
	VectorSet( maxs, 0, 0, 0 );
	for ( index = 1; index < aasworld.numareas; index++ ) {
		if ( index == 1 ) {
			VectorCopy( aasworld.areas[index].mins, mins );
			VectorCopy( aasworld.areas[index].maxs, maxs );
		}
		AddPointToBounds( aasworld.areas[index].mins, mins, maxs );
		AddPointToBounds( aasworld.areas[index].maxs, mins, maxs );
	}
	mins[0] -= 64; mins[1] -= 64; mins[2] -= 64;
	maxs[0] += 64; maxs[1] += 64; maxs[2] += 64;
}

static void RandomPoint( vec3_t point ) {
	vec3_t mins, maxs;
	int axis;

	WorldBox( mins, maxs );
	for ( axis = 0; axis < 3; axis++ ) {
		point[axis] = mins[axis] + Q_random( &seed ) * ( maxs[axis] - mins[axis] );
	}
}

/* Draws points until one is in an area, 32 times at most, and gives the last. */
static void OpenPoint( vec3_t point ) {
	int tries = 0;

	do {
		RandomPoint( point );
	} while ( !AAS_PointAreaNum( point ) && ++tries < 32 );
}

/* An end near the start: along every axis, or only up and down, by one of three reaches. */
static void RandomEnd( const vec3_t start, vec3_t end ) {
	static const float reaches[3] = { 16, 128, 1024 };
	float reach = reaches[Choice( 3 )];
	int axis, shape = Choice( 4 );

	VectorCopy( start, end );
	for ( axis = shape == 1 ? 2 : 0; axis < 3 && shape; axis++ ) {
		end[axis] = start[axis] + Q_crandom( &seed ) * reach;
	}
}

static unsigned crcTable[256];

static unsigned Crc( unsigned crc, const void *data, int length ) {
	const unsigned char *byte = data;
	int index, bit;

	if ( !crcTable[1] ) {
		for ( index = 0; index < 256; index++ ) {
			unsigned value = index;
			for ( bit = 0; bit < 8; bit++ ) {
				value = value & 1 ? 0xedb88320u ^ ( value >> 1 ) : value >> 1;
			}
			crcTable[index] = value;
		}
	}
	while ( length-- ) {
		crc = crcTable[( crc ^ *byte++ ) & 0xff] ^ ( crc >> 8 );
	}
	return crc;
}

/* The fields of a lump's records, each as 32 bits in the order the structure has them. */
static int LumpWords( int lump, int record, int *words ) {
	int count = 0, axis;

#define WORD( value ) ( words[count++] = ( value ) )
#define FLOAT( value ) ( memcpy( &words[count++], &( value ), 4 ) )
	switch ( lump ) {
	case AASLUMP_BBOXES: {
		aas_bbox_t *box = &aasworld.bboxes[record];
		WORD( box->presencetype ); WORD( box->flags );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( box->mins[axis] );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( box->maxs[axis] );
		break;
	}
	case AASLUMP_VERTEXES:
		for ( axis = 0; axis < 3; axis++ ) FLOAT( aasworld.vertexes[record][axis] );
		break;
	case AASLUMP_PLANES:
		for ( axis = 0; axis < 3; axis++ ) FLOAT( aasworld.planes[record].normal[axis] );
		FLOAT( aasworld.planes[record].dist ); WORD( aasworld.planes[record].type );
		break;
	case AASLUMP_EDGES: WORD( aasworld.edges[record].v[0] ); WORD( aasworld.edges[record].v[1] ); break;
	case AASLUMP_EDGEINDEX: WORD( aasworld.edgeindex[record] ); break;
	case AASLUMP_FACES: {
		aas_face_t *face = &aasworld.faces[record];
		WORD( face->planenum ); WORD( face->faceflags ); WORD( face->numedges ); WORD( face->firstedge );
		WORD( face->frontarea ); WORD( face->backarea );
		break;
	}
	case AASLUMP_FACEINDEX: WORD( aasworld.faceindex[record] ); break;
	case AASLUMP_AREAS: {
		aas_area_t *area = &aasworld.areas[record];
		WORD( area->areanum ); WORD( area->numfaces ); WORD( area->firstface );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( area->mins[axis] );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( area->maxs[axis] );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( area->center[axis] );
		break;
	}
	case AASLUMP_AREASETTINGS: {
		aas_areasettings_t *settings = &aasworld.areasettings[record];
		WORD( settings->contents ); WORD( settings->areaflags ); WORD( settings->presencetype );
		WORD( settings->cluster ); WORD( settings->clusterareanum ); WORD( settings->numreachableareas );
		WORD( settings->firstreachablearea );
		break;
	}
	case AASLUMP_REACHABILITY: {
		aas_reachability_t *reach = &aasworld.reachability[record];
		WORD( reach->areanum ); WORD( reach->facenum ); WORD( reach->edgenum );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( reach->start[axis] );
		for ( axis = 0; axis < 3; axis++ ) FLOAT( reach->end[axis] );
		WORD( reach->traveltype ); WORD( reach->traveltime );
		break;
	}
	case AASLUMP_NODES:
		WORD( aasworld.nodes[record].planenum );
		WORD( aasworld.nodes[record].children[0] ); WORD( aasworld.nodes[record].children[1] );
		break;
	case AASLUMP_PORTALS: {
		aas_portal_t *portal = &aasworld.portals[record];
		WORD( portal->areanum ); WORD( portal->frontcluster ); WORD( portal->backcluster );
		WORD( portal->clusterareanum[0] ); WORD( portal->clusterareanum[1] );
		break;
	}
	case AASLUMP_PORTALINDEX: WORD( aasworld.portalindex[record] ); break;
	case AASLUMP_CLUSTERS: {
		aas_cluster_t *cluster = &aasworld.clusters[record];
		WORD( cluster->numareas ); WORD( cluster->numreachabilityareas ); WORD( cluster->numportals );
		WORD( cluster->firstportal );
		break;
	}
	}
#undef WORD
#undef FLOAT
	return count;
}

static int LumpCount( int lump ) {
	const int counts[AAS_LUMPS] = { aasworld.numbboxes, aasworld.numvertexes, aasworld.numplanes, aasworld.numedges,
		aasworld.edgeindexsize, aasworld.numfaces, aasworld.faceindexsize, aasworld.numareas, aasworld.numareasettings,
		aasworld.reachabilitysize, aasworld.numnodes, aasworld.numportals, aasworld.portalindexsize,
		aasworld.numclusters };
	return counts[lump];
}

static void WriteLumps( void ) {
	int lump, record, words[16], count;

	fprintf( trace, "aasfile\t%d\t%d\t%s\n", aasworld.loaded, aasworld.bspchecksum, aasworld.filename );
	/* A file that failed can leave a count without its records (AAS_LoadAASLump). */
	for ( lump = 0; lump < AAS_LUMPS && aasworld.loaded; lump++ ) {
		unsigned crc = 0xffffffffu;

		for ( record = 0; record < LumpCount( lump ); record++ ) {
			count = LumpWords( lump, record, words );
			crc = Crc( crc, words, count * 4 );
		}
		fprintf( trace, "lump\t%d\t%d\t%08x\n", lump, LumpCount( lump ), ~crc );
	}
}

static void DumpLump( int lump ) {
	int record, word, words[16], count;

	for ( record = 0; record < LumpCount( lump ); record++ ) {
		count = LumpWords( lump, record, words );
		fprintf( trace, "record\t%d\t%d\t", lump, record );
		for ( word = 0; word < count; word++ ) {
			fprintf( trace, "%s%x", word ? " " : "", (unsigned)words[word] );
		}
		fputc( '\n', trace );
	}
}

static void Load( char **field ) {
	char text[16];
	int checksum;

	if ( field[2][0] ) {
		Q_strncpyz( text, field[2], sizeof( text ) );
	} else {
		/* The map `loadmap` loaded is still loaded, so this only gives its checksum (bots.c). */
		CM_LoadMap( va( "maps/%s.bsp", field[1] ), qfalse, &checksum );
		Com_sprintf( text, sizeof( text ), "%i", checksum );
	}
	LibVarSet( "sv_mapChecksum", text );
	Com_sprintf( text, sizeof( text ), "%d", AAS_LoadMap( field[1] ) );
	WriteRow( "aasload", text );
}

static void Points( int count ) {
	vec3_t point;
	aas_face_t *face;
	int index, area;

	for ( index = 0; index < count; index++ ) {
		RandomPoint( point );
		area = AAS_PointAreaNum( point );
		FlushPrints();
		fputs( "point\t", trace );
		Bits( point, 3 );
		fprintf( trace, "\t%d\t%d", area, AAS_PointPresenceType( point ) );
		if ( area ) {
			face = AAS_AreaGroundFace( area, point );
			fprintf( trace, "\t%d\t%d", AAS_AreaCluster( area ), face ? (int)( face - aasworld.faces ) : -1 );
		}
		fputc( '\n', trace );
	}
}

static void Traces( int count, int presence, int passent ) {
	vec3_t start, end;
	aas_trace_t result;
	aas_face_t *face;
	int index;

	for ( index = 0; index < count; index++ ) {
		OpenPoint( start );
		RandomEnd( start, end );
		result = AAS_TraceClientBBox( start, end, presence, passent );
		face = AAS_TraceEndFace( &result );
		FlushPrints();
		fprintf( trace, "trace\t%d\t", result.startsolid );
		Bits( &result.fraction, 1 );
		fputc( '\t', trace );
		Bits( result.endpos, 3 );
		fprintf( trace, "\t%d\t%d\t%d\t%d\t%d\n", result.ent, result.lastarea, result.area, result.planenum,
			face ? (int)( face - aasworld.faces ) : -1 );
	}
}

static void TraceAreas( int count, int maximum ) {
	vec3_t start, end, points[64];
	int areas[64], index, found, area;

	if ( maximum > 64 ) {
		maximum = 64;
	}
	for ( index = 0; index < count; index++ ) {
		OpenPoint( start );
		RandomEnd( start, end );
		found = AAS_TraceAreas( start, end, areas, points, maximum );
		FlushPrints();
		fprintf( trace, "areas\t%d", found );
		for ( area = 0; area < found; area++ ) {
			fprintf( trace, "\t%d ", areas[area] );
			Bits( points[area], 3 );
		}
		fputc( '\n', trace );
	}
}

static void Boxes( int count ) {
	vec3_t center, mins, maxs;
	int areas[128], index, found, area, axis;

	for ( index = 0; index < count; index++ ) {
		RandomPoint( center );
		for ( axis = 0; axis < 3; axis++ ) {
			float half = Q_random( &seed ) * 256;
			mins[axis] = center[axis] - half;
			maxs[axis] = center[axis] + half;
		}
		found = AAS_BBoxAreas( mins, maxs, areas, 128 );
		FlushPrints();
		fprintf( trace, "boxes\t%d", found );
		for ( area = 0; area < found; area++ ) {
			fprintf( trace, "\t%d", areas[area] );
		}
		fputc( '\n', trace );
	}
}

static void Information( int count ) {
	aas_areainfo_t info;
	int index, area, size, presence;

	for ( index = 0; index < count; index++ ) {
		area = Choice( aasworld.numareas + 4 ) - 2;
		memset( &info, 0, sizeof( info ) );
		size = AAS_AreaInfo( area, &info );
		presence = AAS_AreaPresenceType( area );
		FlushPrints();
		fprintf( trace, "info\t%d\t%d\t%d", area, size, presence );
		if ( size ) {
			fprintf( trace, "\t%d\t%d\t%d\t%d\t", info.cluster, info.contents, info.flags, info.presencetype );
			Bits( info.mins, 3 );
			fputc( '\t', trace );
			Bits( info.maxs, 3 );
			fputc( '\t', trace );
			Bits( info.center, 3 );
		}
		fputc( '\n', trace );
	}
}

static void Faces( int count ) {
	static const float epsilons[3] = { 0, 0.01f, 1 };
	vec3_t point, mins = { -15, -15, -24 }, maxs = { 15, 15, 32 };
	aas_face_t *face;
	aas_edge_t *edge;
	float epsilon, distances[2];
	int index, facenum, axis;

	if ( aasworld.numfaces < 2 ) {
		return;
	}
	for ( index = 0; index < count; index++ ) {
		facenum = 1 + Choice( aasworld.numfaces - 1 );
		face = &aasworld.faces[facenum];
		edge = &aasworld.edges[abs( aasworld.edgeindex[face->firstedge] )];
		for ( axis = 0; axis < 3; axis++ ) {
			point[axis] = aasworld.vertexes[edge->v[0]][axis] + Q_crandom( &seed ) * 32;
		}
		epsilon = epsilons[Choice( 3 )];
		distances[0] = AAS_BoxOriginDistanceFromPlane( aasworld.planes[face->planenum].normal, mins, maxs, 0 );
		distances[1] = AAS_BoxOriginDistanceFromPlane( aasworld.planes[face->planenum].normal, mins, maxs, 1 );
		fprintf( trace, "face\t%d\t", facenum );
		Bits( point, 3 );
		fprintf( trace, "\t%d\t", AAS_PointInsideFace( facenum, point, epsilon ) );
		Bits( distances, 2 );
		fputc( '\n', trace );
	}
}

/* Updates entities at random: a player's box, a random box, a model, or nothing, which unlinks it. */
static void Entities( int count, int maximum ) {
	bot_entitystate_t state;
	aas_link_t *link;
	int index, entnum, kind, axis, code;

	for ( index = 0; index < count; index++ ) {
		entnum = Choice( maximum );
		kind = Choice( 8 );
		memset( &state, 0, sizeof( state ) );
		state.type = Choice( 5 );
		state.flags = Choice( 4 );
		RandomPoint( state.origin );
		VectorCopy( state.origin, state.old_origin );
		if ( kind >= 4 && kind < 6 && CM_NumInlineModels() > 1 ) {
			state.solid = SOLID_BSP;
			state.modelindex = 1 + Choice( CM_NumInlineModels() - 1 );
		} else {
			state.solid = kind < 6 ? SOLID_BBOX : 0;
			state.modelindex = Choice( 4 );
		}
		if ( kind < 2 ) {
			VectorSet( state.mins, -15, -15, -24 );
			VectorSet( state.maxs, 15, 15, 32 );
		} else {
			for ( axis = 0; axis < 3; axis++ ) {
				state.maxs[axis] = Q_random( &seed ) * 64;
				state.mins[axis] = -Q_random( &seed ) * 64;
			}
		}
		if ( kind == 6 ) {
			state.angles[YAW] = Q_crandom( &seed ) * 180;
		}
		code = AAS_UpdateEntity( entnum, kind == 7 ? NULL : &state );
		FlushPrints();
		fprintf( trace, "update\t%d\t%d", entnum, code );
		for ( link = aasworld.entities ? aasworld.entities[entnum].areas : NULL; link; link = link->next_area ) {
			fprintf( trace, "\t%d", link->areanum );
		}
		fputc( '\n', trace );
	}
	for ( index = 0; index < aasworld.numareas && aasworld.arealinkedentities; index++ ) {
		if ( !aasworld.arealinkedentities[index] ) {
			continue;
		}
		fprintf( trace, "linked\t%d", index );
		for ( link = aasworld.arealinkedentities[index]; link; link = link->next_ent ) {
			fprintf( trace, "\t%d", link->entnum );
		}
		fputc( '\n', trace );
	}
	for ( count = 0, link = aasworld.freelinks; link; link = link->next_ent ) {
		count++;
	}
	fprintf( trace, "free\t%d\n", count );
}

static void Entity( int entnum ) {
	aas_entityinfo_t *info;
	vec3_t origin;
	int found;

	if ( !aasworld.entities || entnum < 0 || entnum >= aasworld.maxentities ) {
		fprintf( trace, "entity\t%d\tnone\n", entnum );
		return;
	}
	info = &aasworld.entities[entnum].i;
	fprintf( trace, "entity\t%d\t%d\t%d\t%d\t", info->valid, info->type, info->flags, info->number );
	Bits( &info->ltime, 1 );
	fputc( ' ', trace );
	Bits( &info->update_time, 1 );
	fputc( '\t', trace );
	Bits( info->origin, 3 );
	fputc( ' ', trace );
	Bits( info->angles, 3 );
	fputc( ' ', trace );
	Bits( info->old_origin, 3 );
	fputc( ' ', trace );
	Bits( info->lastvisorigin, 3 );
	fputc( ' ', trace );
	Bits( info->mins, 3 );
	fputc( ' ', trace );
	Bits( info->maxs, 3 );
	fprintf( trace, "\t%d %d %d %d\n", info->groundent, info->solid, info->modelindex, info->modelindex2 );
	fprintf( trace, "next\t%d\tnearest\t%d\n", AAS_NextEntity( entnum ), AAS_NearestEntity( info->origin, info->modelindex ) );
	found = AAS_OriginOfMoverWithModelNum( info->modelindex, origin );
	fprintf( trace, "mover\t%d", found );
	if ( found ) {
		fputc( '\t', trace );
		Bits( origin, 3 );
	}
	fputc( '\n', trace );
}

static void Epairs( void ) {
	char value[MAX_EPAIRKEY], small[4];
	vec3_t vector;
	float number;
	int ent, integer, found, last = 0;

	for ( ent = AAS_NextBSPEntity( 0 ); ent; ent = AAS_NextBSPEntity( ent ) ) {
		last = ent;
		found = AAS_ValueForBSPEpairKey( ent, "classname", value, sizeof( value ) );
		FlushPrints();
		fprintf( trace, "epairs\t%d\t%d\t", ent, found );
		WriteEscaped( value );
		found = AAS_VectorForBSPEpairKey( ent, "origin", vector );
		fprintf( trace, "\t%d ", found );
		Bits( vector, 3 );
		found = AAS_FloatForBSPEpairKey( ent, "angle", &number );
		fprintf( trace, "\t%d ", found );
		Bits( &number, 1 );
		found = AAS_IntForBSPEpairKey( ent, "spawnflags", &integer );
		fprintf( trace, "\t%d %d", found, integer );
		found = AAS_ValueForBSPEpairKey( ent, "model", small, sizeof( small ) );
		fprintf( trace, "\t%d ", found );
		WriteEscaped( small );
		fputc( '\n', trace );
	}
	/* The world, and the number past the last entity, are out of range. */
	found = AAS_ValueForBSPEpairKey( 0, "classname", value, sizeof( value ) );
	FlushPrints();
	fprintf( trace, "range\t0\t%d\n", found );
	found = AAS_ValueForBSPEpairKey( last + 1, "classname", value, sizeof( value ) );
	FlushPrints();
	fprintf( trace, "range\t%d\t%d\n", last + 1, found );
}

int RunBotNavigationStep( int count, char **field ) {
	char text[16];

	if ( !strcmp( field[0], "aassetup" ) ) {
		Com_sprintf( text, sizeof( text ), "%d", AAS_Setup() );
		WriteRow( "aassetup", text );
	} else if ( !strcmp( field[0], "aasload" ) ) {
		Load( field );
	} else if ( !strcmp( field[0], "aaslumps" ) ) {
		WriteLumps();
	} else if ( !strcmp( field[0], "aasdump" ) ) {
		DumpLump( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "aasframe" ) ) {
		if ( aasworld.loaded ) {
			aasworld.initialized = qtrue;
		}
		Com_sprintf( text, sizeof( text ), "%d", AAS_StartFrame( (float)atof( field[1] ) ) );
		WriteRow( "aasframe", text );
	} else if ( !strcmp( field[0], "aaspoints" ) ) {
		seed = atoi( field[1] );
		Points( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aastraces" ) ) {
		seed = atoi( field[1] );
		Traces( atoi( field[2] ), atoi( field[3] ), atoi( field[4] ) );
	} else if ( !strcmp( field[0], "aasareas" ) ) {
		seed = atoi( field[1] );
		TraceAreas( atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "aasboxes" ) ) {
		seed = atoi( field[1] );
		Boxes( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aasinfo" ) ) {
		seed = atoi( field[1] );
		Information( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aasfaces" ) ) {
		seed = atoi( field[1] );
		Faces( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aasentities" ) ) {
		seed = atoi( field[1] );
		Entities( atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "aasentity" ) ) {
		Entity( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "aasepairs" ) ) {
		Epairs();
	} else if ( !strcmp( field[0], "aasshutdown" ) ) {
		AAS_Shutdown();
	} else {
		return 0;
	}
	return 1;
}
