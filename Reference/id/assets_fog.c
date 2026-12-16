/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's fog. RB_CalcFogTexCoords and R_FogFactor (tr_shade_calc.c, tr_image.c) for
the vertices assets_stages.c's `vertex` verb added, in a view set up by id's R_RotateForViewer and R_RotateForEntity
(tr_main.c). The fog number stays in tess.fogNum, so assets_stages.c's `stage` verb then fades its colours as
ComputeColors does.

Verbs:
  fog <index> <r> <g> <b> <a> <depth> <surface> <normal> <dist>
                                fog volume <index> of a small world: colorInt's bytes, depthForOpaque, whether it
                                has a visible side, and that side's plane, made into a surface as R_LoadFogs does
  fogview <origin> <forward> <left> <up>
                                tr.viewParms.or, then R_RotateForViewer; the world's orientation is backEnd.or
  fogentity world               backEnd.or is the world's orientation again
  fogentity <origin> <forward> <left> <up>
                                backEnd.or is an entity's, from R_RotateForEntity
  fognum <n>                    tess.fogNum
  fogcoords                     writes `fogcoord <i> <colour> <s> <t> <density>` for each vertex: the fog pass's
                                colour (colorInt) and coordinates, and R_FogFactor at them
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

void R_RotateForViewer( void );

static float Number( const char *text ) { return strtof( text, NULL ); }

/* The fogs of a small world; volume 0 is unused, as in a loaded map. */
static fog_t fogs[8];
static world_t fogWorld;

static void ReadFogVector( char **field, vec3_t out ) {
	int i;

	for ( i = 0; i < 3; i++ ) {
		out[i] = Number( field[i] );
	}
}

static void PrepareFog( void ) {
	static int isPrepared;

	if ( isPrepared ) {
		return;
	}
	isPrepared = 1;
	R_InitFogTable();
	fogWorld.fogs = fogs;
	fogWorld.numfogs = 8;
	tr.world = &fogWorld;
}

int RunFogStep( int count, char **field ) {
	fog_t *fog;
	trRefEntity_t ent;
	float s[SHADER_MAX_VERTEXES][2];
	float d;
	vec3_t normal;
	int i;

	if ( strcmp( field[0], "fog" ) && strcmp( field[0], "fogview" ) && strcmp( field[0], "fogentity" )
		&& strcmp( field[0], "fognum" ) && strcmp( field[0], "fogcoords" ) ) {
		return 0;
	}
	PrepareFog();
	if ( !strcmp( field[0], "fog" ) ) {
		fog = fogs + atoi( field[1] );
		for ( i = 0; i < 4; i++ ) {
			( ( byte * )&fog->colorInt )[i] = atoi( field[2 + i] );
		}
		/* R_LoadFogs (tr_bsp.c). */
		d = Number( field[6] );
		d = d < 1 ? 1 : d;
		fog->tcScale = 1.0f / ( d * 8 );
		if ( !atoi( field[7] ) ) {
			fog->hasSurface = qfalse;
		} else {
			fog->hasSurface = qtrue;
			ReadFogVector( field + 8, normal );
			VectorSubtract( vec3_origin, normal, fog->surface );
			fog->surface[3] = -Number( field[11] );
		}
	} else if ( !strcmp( field[0], "fogview" ) ) {
		ReadFogVector( field + 1, tr.viewParms.or.origin );
		for ( i = 0; i < 3; i++ ) {
			ReadFogVector( field + 4 + 3 * i, tr.viewParms.or.axis[i] );
		}
		R_RotateForViewer();
		backEnd.viewParms = tr.viewParms;
		backEnd.or = backEnd.viewParms.world;
	} else if ( !strcmp( field[0], "fogentity" ) ) {
		if ( !strcmp( field[1], "world" ) ) {
			backEnd.or = backEnd.viewParms.world;
		} else {
			Com_Memset( &ent, 0, sizeof( ent ) );
			ReadFogVector( field + 1, ent.e.origin );
			for ( i = 0; i < 3; i++ ) {
				ReadFogVector( field + 4 + 3 * i, ent.e.axis[i] );
			}
			R_RotateForEntity( &ent, &backEnd.viewParms, &backEnd.or );
		}
	} else if ( !strcmp( field[0], "fognum" ) ) {
		tess.fogNum = atoi( field[1] );
	} else {
		fog = tr.world->fogs + tess.fogNum;
		RB_CalcFogTexCoords( s[0] );
		for ( i = 0; i < tess.numVertexes; i++ ) {
			WriteFormatted( "fogcoord", "%d %02x%02x%02x%02x %08x %08x %08x", i, ( ( byte * )&fog->colorInt )[0],
				( ( byte * )&fog->colorInt )[1], ( ( byte * )&fog->colorInt )[2], ( ( byte * )&fog->colorInt )[3],
				Bits( s[i][0] ), Bits( s[i][1] ), Bits( R_FogFactor( s[i][0], s[i][1] ) ) );
		}
	}
	return 1;
}
