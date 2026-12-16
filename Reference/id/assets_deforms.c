/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's vertex deforms and effect entities' surfaces. RB_DeformTessGeometry (tr_shade_calc.c, with tr_shadows.c's
RB_ProjectionShadowDeform and tr_surface.c's RB_AddQuadStampExt) runs a shader's deforms over the vertices that
assets_stages.c's `vertex` verb added and the triangles `triangle` adds, and the vertices and triangles it leaves
are written. Each `deform` starts from those vertices again. `effect` runs tr_surface.c's RB_SurfaceEntity for a
sprite, rail or lightning bolt into an empty tess and writes what it made, then puts the vertices back.

Verbs:
  triangle <a b c>                              adds a triangle (tess.indexes)
  clearindexes                                  removes them all
  deformview <forward> <left> <up> <mirror>     backEnd.viewParms.or.axis and isMirror
  deformentity <world|entity> <origin> <forward> <left> <up> <nonnormalized> <shadow plane> <light direction>
                                                backEnd.currentEntity and backEnd.or; an entity's axes are also its own
  rendertext <number> <text>                    backEnd.refdef.text
  deform <shader> <time> <view time>            runs the shader's deforms at a time in seconds and a view time in
                                                milliseconds; writes `deformed` with the counts, then `point` and
                                                `index` rows
  effectview <origin>                           backEnd.viewParms.or.origin
  railcvars <width> <core width> <segment>      r_railWidth, r_railCoreWidth and r_railSegmentLength
  effect <type> <origin> <old origin> <radius> <rotation> <r g b a>
                                                runs RB_SurfaceEntity for an entity of that reType; writes `effect`
                                                with the counts, then `point` and `index` rows. The points start with
                                                zeros and colours of ff, which is what the port gives what id leaves
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"
#include "renderer/tr_shadows.c"

shader_t *Id_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage );
void RB_DeformTessGeometry( void );
void RB_SurfaceEntity( surfaceType_t *surfType );

/* tr_init.c's cvars, which tr_surface.c's rails read. */
cvar_t *r_railWidth, *r_railCoreWidth, *r_railSegmentLength;

static trRefEntity_t deformEntity;
static vec4_t savedPoints[SHADER_MAX_VERTEXES], savedNormals[SHADER_MAX_VERTEXES];
static vec2_t savedCoordinates[SHADER_MAX_VERTEXES][2];
static color4ub_t savedColours[SHADER_MAX_VERTEXES];
static glIndex_t savedIndexes[SHADER_MAX_INDEXES];
static int savedVertexCount, savedIndexCount;

static float Number( const char *text ) { return strtof( text, NULL ); }

static void ReadVector( char **field, vec3_t vector ) {
	vector[0] = Number( field[0] );
	vector[1] = Number( field[1] );
	vector[2] = Number( field[2] );
}

/* Makes the rail cvars with tr_init.c's defaults the first time. */
static void RailCvars( void ) {
	if ( !r_railWidth ) {
		r_railWidth = Cvar_Get( "r_railWidth", "16", CVAR_ARCHIVE );
		r_railCoreWidth = Cvar_Get( "r_railCoreWidth", "6", CVAR_ARCHIVE );
		r_railSegmentLength = Cvar_Get( "r_railSegmentLength", "32", CVAR_ARCHIVE );
	}
}

/* Saves the vertices and triangles that `vertex` and `triangle` added. */
static void SaveTess( void ) {
	savedVertexCount = tess.numVertexes;
	savedIndexCount = tess.numIndexes;
	Com_Memcpy( savedPoints, tess.xyz, sizeof( savedPoints ) );
	Com_Memcpy( savedNormals, tess.normal, sizeof( savedNormals ) );
	Com_Memcpy( savedCoordinates, tess.texCoords, sizeof( savedCoordinates ) );
	Com_Memcpy( savedColours, tess.vertexColors, sizeof( savedColours ) );
	Com_Memcpy( savedIndexes, tess.indexes, sizeof( savedIndexes ) );
}

/* Writes the points and triangles in tess, then puts the saved ones back. */
static void WriteAndRestoreTess( void ) {
	int i;

	for ( i = 0; i < tess.numVertexes; i++ ) {
		WriteFormatted( "point", "%d %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %02x%02x%02x%02x", i,
			Bits( tess.xyz[i][0] ), Bits( tess.xyz[i][1] ), Bits( tess.xyz[i][2] ), Bits( tess.normal[i][0] ),
			Bits( tess.normal[i][1] ), Bits( tess.normal[i][2] ), Bits( tess.texCoords[i][0][0] ),
			Bits( tess.texCoords[i][0][1] ), Bits( tess.texCoords[i][1][0] ), Bits( tess.texCoords[i][1][1] ),
			tess.vertexColors[i][0], tess.vertexColors[i][1], tess.vertexColors[i][2], tess.vertexColors[i][3] );
	}
	for ( i = 0; i + 2 < tess.numIndexes; i += 3 ) {
		WriteFormatted( "index", "%d %d %d", tess.indexes[i], tess.indexes[i + 1], tess.indexes[i + 2] );
	}
	tess.numVertexes = savedVertexCount;
	tess.numIndexes = savedIndexCount;
	Com_Memcpy( tess.xyz, savedPoints, sizeof( savedPoints ) );
	Com_Memcpy( tess.normal, savedNormals, sizeof( savedNormals ) );
	Com_Memcpy( tess.texCoords, savedCoordinates, sizeof( savedCoordinates ) );
	Com_Memcpy( tess.vertexColors, savedColours, sizeof( savedColours ) );
	Com_Memcpy( tess.indexes, savedIndexes, sizeof( savedIndexes ) );
}

/* Runs RB_SurfaceEntity for one entity into an empty tess and writes what it made. */
static void Effect( char **field ) {
	int i;

	RailCvars();
	SaveTess();
	Com_Memset( &deformEntity, 0, sizeof( deformEntity ) );
	deformEntity.e.reType = atoi( field[1] );
	ReadVector( field + 2, deformEntity.e.origin );
	ReadVector( field + 5, deformEntity.e.oldorigin );
	deformEntity.e.radius = Number( field[8] );
	deformEntity.e.rotation = Number( field[9] );
	for ( i = 0; i < 4; i++ ) {
		deformEntity.e.shaderRGBA[i] = atoi( field[10 + i] );
	}
	backEnd.currentEntity = &deformEntity;
	tess.numVertexes = 0;
	tess.numIndexes = 0;
	Com_Memset( tess.xyz, 0, sizeof( tess.xyz ) );
	Com_Memset( tess.normal, 0, sizeof( tess.normal ) );
	Com_Memset( tess.texCoords, 0, sizeof( tess.texCoords ) );
	Com_Memset( tess.vertexColors, 0xff, sizeof( tess.vertexColors ) );
	RB_SurfaceEntity( NULL );
	WriteFormatted( "effect", "%d %d", tess.numVertexes, tess.numIndexes );
	WriteAndRestoreTess();
}

/* Runs the deforms on a copy of the vertices and triangles, writes what they left, and puts the copy back. */
static void Deform( char **field ) {
	shader_t *shader;

	shader = Id_FindShader( field[1], LIGHTMAP_NONE, qtrue );
	SaveTess();
	tess.shader = shader;
	tess.shaderTime = Number( field[2] );
	backEnd.refdef.time = atoi( field[3] );
	RB_DeformTessGeometry();
	WriteFormatted( "deformed", "%d %d %d", shader->numDeforms, tess.numVertexes, tess.numIndexes );
	WriteAndRestoreTess();
}

int RunDeformStep( int count, char **field ) {
	int i, n;

	if ( !strcmp( field[0], "triangle" ) ) {
		for ( i = 0; i < 3; i++ ) {
			tess.indexes[tess.numIndexes++] = atoi( field[1 + i] );
		}
	} else if ( !strcmp( field[0], "clearindexes" ) ) {
		tess.numIndexes = 0;
	} else if ( !strcmp( field[0], "deformview" ) ) {
		for ( i = 0; i < 3; i++ ) {
			ReadVector( field + 1 + 3 * i, backEnd.viewParms.or.axis[i] );
		}
		backEnd.viewParms.isMirror = atoi( field[10] );
	} else if ( !strcmp( field[0], "deformentity" ) ) {
		backEnd.currentEntity = strcmp( field[1], "world" ) ? &deformEntity : &tr.worldEntity;
		ReadVector( field + 2, backEnd.or.origin );
		for ( i = 0; i < 3; i++ ) {
			ReadVector( field + 5 + 3 * i, backEnd.or.axis[i] );
			VectorCopy( backEnd.or.axis[i], deformEntity.e.axis[i] );
		}
		VectorCopy( backEnd.or.origin, deformEntity.e.origin );
		deformEntity.e.nonNormalizedAxes = atoi( field[14] );
		deformEntity.e.shadowPlane = Number( field[15] );
		ReadVector( field + 16, deformEntity.lightDir );
	} else if ( !strcmp( field[0], "rendertext" ) ) {
		n = atoi( field[1] );
		Q_strncpyz( backEnd.refdef.text[n], count > 2 ? field[2] : "", sizeof( backEnd.refdef.text[n] ) );
	} else if ( !strcmp( field[0], "deform" ) ) {
		Deform( field );
	} else if ( !strcmp( field[0], "effectview" ) ) {
		ReadVector( field + 1, backEnd.viewParms.or.origin );
	} else if ( !strcmp( field[0], "railcvars" ) ) {
		RailCvars();
		Cvar_Set( "r_railWidth", field[1] );
		Cvar_Set( "r_railCoreWidth", field[2] );
		Cvar_Set( "r_railSegmentLength", field[3] );
	} else if ( !strcmp( field[0], "effect" ) ) {
		Effect( field );
	} else {
		return 0;
	}
	return 1;
}
