/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's collision code (cm_load.c, cm_patch.c,
cm_polylib.c, cm_test.c, cm_trace.c).

The queries are drawn from id's own Q_rand, so a step holds only a seed and a count, and the Swift test draws
the same ones (CollisionQueries.swift). Keep the order of the draws the same in both. Floats are written as
their bits in hexadecimal.
*/
#include "capture.h"
#include "qcommon/cm_local.h"
#include "qcommon/cm_patch.h"

#define HUNK_SIZE ( 96 << 20 )
#define MAX_LEAFS 1024

static byte *hunk;
static int hunkUsed, seed;

/* The files under test allocate here (idcapture.py): id's own hunk keeps addresses in an int. */
void *Sq3_HunkAlloc( int size, ha_pref preference ) {
	void *memory = hunk + hunkUsed;

	hunkUsed += ( size + 31 ) & ~31;
	if ( hunkUsed > HUNK_SIZE ) {
		fprintf( stderr, "idcapture: the map needs a larger hunk\n" );
		exit( 1 );
	}
	return memory;
}

static void Bits( const float *values, int count ) {
	int index;

	for ( index = 0; index < count; index++ ) {
		fprintf( trace, "%08x", *(const unsigned int *)&values[index] );
	}
}

static void LoadMap( const char *path ) {
	int checksum, index, patches = 0;

	if ( !hunk ) {
		hunk = malloc( HUNK_SIZE );
	}
	memset( hunk, 0, HUNK_SIZE );
	hunkUsed = 0;
	CM_LoadMap( path, qfalse, &checksum );
	for ( index = 0; index < cm.numSurfaces; index++ ) {
		patches += cm.surfaces[index] != NULL;
	}
	FlushPrints();
	fprintf( trace, "map\t%08x\t%d\t%d\t%d\t%d\t%d\n", (unsigned)checksum, CM_NumInlineModels(), CM_NumClusters(),
		cm.numAreas, cm.numLeafs, patches );
}

/* Every patch's planes, then its facets, each a plane and the planes that bound it, marked when they face in. */
static void WritePatches( void ) {
	int index, plane, facet, border;

	for ( index = 0; index < cm.numSurfaces; index++ ) {
		const patchCollide_t *patch = cm.surfaces[index] ? cm.surfaces[index]->pc : NULL;
		if ( !patch ) {
			continue;
		}
		fprintf( trace, "patch\t%d\t%x\t%x\n", index, cm.surfaces[index]->contents, cm.surfaces[index]->surfaceFlags );
		for ( plane = 0; plane < patch->numPlanes; plane++ ) {
			fprintf( trace, "plane\t" );
			Bits( patch->planes[plane].plane, 4 );
			fprintf( trace, "\t%d\n", patch->planes[plane].signbits );
		}
		for ( facet = 0; facet < patch->numFacets; facet++ ) {
			const facet_t *current = &patch->facets[facet];
			if ( current->numBorders > 4 + 6 + 16 ) {
				fprintf( stderr, "idcapture: a facet overran its borders\n" );
				exit( 1 );
			}
			fprintf( trace, "facet\t%d", current->surfacePlane );
			for ( border = 0; border < current->numBorders; border++ ) {
				fprintf( trace, "\t%d%s", current->borderPlanes[border], current->borderInward[border] ? "i" : "o" );
			}
			fputc( '\n', trace );
		}
	}
}

/* What each cluster sees, one character for each cluster, from outside every cluster first. */
static void WriteVisibility( void ) {
	int viewer, cluster;

	for ( viewer = -1; viewer < CM_NumClusters(); viewer++ ) {
		const byte *row = CM_ClusterPVS( viewer );
		fprintf( trace, "sees\t" );
		for ( cluster = 0; cluster < CM_NumClusters(); cluster++ ) {
			fputc( row[cluster >> 3] & ( 1 << ( cluster & 7 ) ) ? '1' : '0', trace );
		}
		fputc( '\n', trace );
	}
}

/* Which areas are connected, as the bits a snapshot sends, from no area first. */
static void WriteAreas( void ) {
	byte bits[MAX_MAP_AREA_BYTES];
	int area, other, index, count;

	for ( area = -1; area < cm.numAreas; area++ ) {
		memset( bits, 0, sizeof( bits ) );
		count = CM_WriteAreaBits( bits, area );
		fprintf( trace, "area\t%d\t", area );
		for ( index = 0; index < count; index++ ) {
			fprintf( trace, "%02x", bits[index] );
		}
		fputc( '\t', trace );
		for ( other = -1; other < cm.numAreas; other++ ) {
			fputc( CM_AreasConnected( area, other ) ? '1' : '0', trace );
		}
		fputc( '\n', trace );
	}
}

static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static void PointIn( const vec3_t mins, const vec3_t maxs, float margin, vec3_t point ) {
	int axis;

	for ( axis = 0; axis < 3; axis++ ) {
		float low = mins[axis] - margin, high = maxs[axis] + margin;
		point[axis] = low + Q_random( &seed ) * ( high - low );
	}
}

/* A point that isn't in a wall, when one turns up in 32 tries. */
static void OpenPoint( vec3_t point ) {
	vec3_t mins, maxs;
	int attempt;

	CM_ModelBounds( 0, mins, maxs );
	for ( attempt = 0; attempt < 32; attempt++ ) {
		PointIn( mins, maxs, 0, point );
		if ( !( CM_PointContents( point, 0 ) & CONTENTS_SOLID ) && CM_LeafCluster( CM_PointLeafnum( point ) ) >= 0 ) {
			return;
		}
	}
}

static void RandomBox( vec3_t mins, vec3_t maxs ) {
	int axis, shape = Choice( 6 );

	VectorClear( mins );
	VectorClear( maxs );
	if ( shape == 1 || shape == 2 ) {
		VectorSet( mins, -15, -15, -24 );
		VectorSet( maxs, 15, 15, shape == 1 ? 32 : 16 );
	} else if ( shape > 2 ) {
		for ( axis = 0; axis < 3; axis++ ) {
			maxs[axis] = Q_random( &seed ) * ( shape == 3 ? 8 : 64 );
			mins[axis] = shape == 5 ? Q_random( &seed ) * -64 : -maxs[axis];
		}
	}
}

static void RandomEnd( const vec3_t start, vec3_t end ) {
	static const float reaches[4] = { 16, 128, 1024, 8192 };
	float reach = reaches[Choice( 4 )];
	int axis, shape = Choice( 8 );

	VectorCopy( start, end );
	for ( axis = shape == 1 ? 2 : 0; axis < 3 && shape; axis++ ) {
		end[axis] = start[axis] + Q_crandom( &seed ) * reach;
	}
}

static int RandomMask( void ) {
	static const int masks[5] = { -1, CONTENTS_SOLID, CONTENTS_SOLID | CONTENTS_PLAYERCLIP | CONTENTS_BODY,
		CONTENTS_SOLID | CONTENTS_BODY | CONTENTS_CORPSE, CONTENTS_WATER | CONTENTS_LAVA | CONTENTS_SLIME };
	return masks[Choice( 5 )];
}

/* Where a model is: at its place in the map, moved, moved and turned about z, or moved and turned freely. */
static void RandomPlacement( vec3_t origin, vec3_t angles ) {
	int axis, shape = Choice( 4 );

	VectorClear( origin );
	VectorClear( angles );
	for ( axis = 0; axis < 3 && shape; axis++ ) {
		origin[axis] = Q_crandom( &seed ) * 256;
	}
	if ( shape == 2 ) {
		angles[YAW] = Q_crandom( &seed ) * 360;
	}
	for ( axis = 0; axis < 3 && shape == 3; axis++ ) {
		angles[axis] = Q_crandom( &seed ) * 360;
	}
}

/* Where no plane was hit the numbers are all zero, and turning them with a model can make some of them -0. The
port has no plane then, so the signs are left out. */
static void WriteTrace( const trace_t *result ) {
	const float *normal = VectorCompare( result->plane.normal, vec3_origin ) ? vec3_origin : result->plane.normal;

	fprintf( trace, "trace\t%d%d\t", result->startsolid != 0, result->allsolid != 0 );
	Bits( &result->fraction, 1 );
	fputc( '\t', trace );
	Bits( result->endpos, 3 );
	fputc( '\t', trace );
	Bits( normal, 3 );
	Bits( &result->plane.dist, 1 );
	fprintf( trace, "\t%x\t%x\n", (unsigned)result->surfaceFlags, (unsigned)result->contents );
}

static void TraceWorld( int capsule ) {
	vec3_t start, end, mins, maxs;
	trace_t result;
	int mask;

	OpenPoint( start );
	RandomEnd( start, end );
	RandomBox( mins, maxs );
	mask = RandomMask();
	CM_BoxTrace( &result, start, end, mins, maxs, 0, mask, capsule );
	WriteTrace( &result );
}

/* Against a part of the map, or a box or capsule made for the trace, first as it is and then placed. */
static void TraceModel( const char *kind, int capsule ) {
	vec3_t start, end, mins, maxs, modelMins, modelMaxs, origin, angles;
	trace_t result;
	clipHandle_t model;
	int mask;

	if ( !strcmp( kind, "submodel" ) ) {
		model = CM_InlineModel( 1 + Choice( CM_NumInlineModels() - 1 ) );
		CM_ModelBounds( model, modelMins, modelMaxs );
	} else {
		RandomBox( modelMins, modelMaxs );
		model = 0;
	}
	PointIn( modelMins, modelMaxs, 64, start );
	RandomEnd( start, end );
	RandomBox( mins, maxs );
	mask = RandomMask();
	RandomPlacement( origin, angles );
	if ( !model ) {
		model = CM_TempBoxModel( modelMins, modelMaxs, !strcmp( kind, "capsule" ) );
	}
	CM_BoxTrace( &result, start, end, mins, maxs, model, mask, capsule );
	WriteTrace( &result );
	if ( strcmp( kind, "submodel" ) ) {
		/* A box traced against a capsule leaves its own box as the temporary model. */
		model = CM_TempBoxModel( modelMins, modelMaxs, !strcmp( kind, "capsule" ) );
	}
	VectorAdd( start, origin, start );
	VectorAdd( end, origin, end );
	CM_TransformedBoxTrace( &result, start, end, mins, maxs, model, mask, origin, angles, capsule );
	WriteTrace( &result );
}

static void WritePoint( void ) {
	vec3_t point, mins, maxs, origin, angles;
	int leaf, model;

	CM_ModelBounds( 0, mins, maxs );
	PointIn( mins, maxs, 0, point );
	leaf = CM_PointLeafnum( point );
	fprintf( trace, "point\t%d\t%d\t%d\t%x", leaf, CM_LeafCluster( leaf ), CM_LeafArea( leaf ),
		(unsigned)CM_PointContents( point, 0 ) );
	if ( CM_NumInlineModels() > 1 ) {
		model = CM_InlineModel( 1 + Choice( CM_NumInlineModels() - 1 ) );
		CM_ModelBounds( model, mins, maxs );
		PointIn( mins, maxs, 0, point );
		RandomPlacement( origin, angles );
		fprintf( trace, "\t%x", (unsigned)CM_PointContents( point, model ) );
		VectorAdd( point, origin, point );
		fprintf( trace, "\t%x", (unsigned)CM_TransformedPointContents( point, model, origin, angles ) );
	}
	RandomBox( mins, maxs );
	PointIn( mins, maxs, 1, point );
	model = CM_TempBoxModel( mins, maxs, qfalse );
	fprintf( trace, "\t%x\n", (unsigned)CM_PointContents( point, model ) );
}

static void WriteLeafs( int limit ) {
	vec3_t mins, maxs, point;
	int leafs[MAX_LEAFS], count, index, last;

	CM_ModelBounds( 0, mins, maxs );
	PointIn( mins, maxs, 0, point );
	RandomBox( mins, maxs );
	VectorAdd( mins, point, mins );
	VectorAdd( maxs, point, maxs );
	count = CM_BoxLeafnums( mins, maxs, leafs, limit, &last );
	fprintf( trace, "leafs\t%d", last );
	for ( index = 0; index < count; index++ ) {
		fprintf( trace, "\t%d", leafs[index] );
	}
	fputc( '\n', trace );
}

static void WriteModels( void ) {
	vec3_t mins, maxs;
	int model;

	for ( model = 0; model < CM_NumInlineModels(); model++ ) {
		CM_ModelBounds( CM_InlineModel( model ), mins, maxs );
		fprintf( trace, "bounds\t" );
		Bits( mins, 3 );
		Bits( maxs, 3 );
		fputc( '\n', trace );
	}
}

int RunCollisionStep( int count, char **field ) {
	int repeat = atoi( field[2] );

	if ( !strcmp( field[0], "loadmap" ) ) {
		LoadMap( field[1] );
	} else if ( !strcmp( field[0], "patches" ) ) {
		WritePatches();
	} else if ( !strcmp( field[0], "models" ) ) {
		WriteModels();
	} else if ( !strcmp( field[0], "visibility" ) ) {
		WriteVisibility();
	} else if ( !strcmp( field[0], "areas" ) ) {
		WriteAreas();
	} else if ( !strcmp( field[0], "portal" ) ) {
		CM_AdjustAreaPortalState( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "points" ) ) {
		for ( seed = atoi( field[1] ); repeat > 0; repeat-- ) {
			WritePoint();
		}
	} else if ( !strcmp( field[0], "leafs" ) ) {
		for ( seed = atoi( field[1] ); repeat > 0; repeat-- ) {
			WriteLeafs( atoi( field[3] ) );
		}
	} else if ( !strcmp( field[0], "traces" ) ) {
		/* A seed, a count, the moving shape (box or capsule) and what it moves through. */
		for ( seed = atoi( field[1] ); repeat > 0; repeat-- ) {
			if ( !strcmp( field[4], "world" ) ) {
				TraceWorld( !strcmp( field[3], "capsule" ) );
			} else {
				TraceModel( field[4], !strcmp( field[3], "capsule" ) );
			}
		}
	} else {
		return 0;
	}
	return 1;
}
