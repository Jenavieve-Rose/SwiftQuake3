/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's sky. tr_sky.c clips the triangles assets_stages.c's `vertex` and
assets_deforms.c's `triangle` verbs added against the sky box, then DrawSkyBox and R_BuildCloudData make the far
box's sides and the cloud layer. The OpenGL calls DrawSkySide makes are recorded instead, so the sides' strips are
written as they would have been drawn. Parsing a sky shader runs R_InitSkyTexCoords, as in id.

Verbs:
  skyview <origin> <far>      backEnd.viewParms.or.origin and zFar
  sky <shader>                clips, then writes `skybounds` for each side, `skyside`, `strip` and `skypoint` for
                              each strip of the far box when the shader has one, and `clouds` with the counts, then
                              `point` and `index` rows for the cloud layer. The vertices are put back after
  cloudtable <shader> <side>  writes the side's 81 `cloud` coordinates, which the last sky parsed set
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

shader_t *Id_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage );

/* DrawSkySide's OpenGL calls, recorded. */
static int stripPoints;
static float stripCoordinates[2];
static void RecordBind( image_t *image ) { WriteFormatted( "skyside", "%s", image->imgName ); }
static void RecordBegin( int mode ) { stripPoints = 0; }
static void RecordCoordinates( const float *st ) { stripCoordinates[0] = st[0]; stripCoordinates[1] = st[1]; }
static void RecordPoint( const float *xyz ) {
	WriteFormatted( "skypoint", "%d %08x %08x %08x %08x %08x", stripPoints++, Bits( xyz[0] ), Bits( xyz[1] ),
		Bits( xyz[2] ), Bits( stripCoordinates[0] ), Bits( stripCoordinates[1] ) );
}
static void RecordEnd( void ) { WriteFormatted( "strip", "%d", stripPoints ); }
static void Ignore( void ) {}

#undef qglBegin
#undef qglEnd
#undef qglTexCoord2fv
#undef qglVertex3fv
#undef qglColor3f
#undef qglPushMatrix
#undef qglPopMatrix
#undef qglTranslatef
#undef qglDepthRange
#undef qglLoadMatrixf
#define GL_Bind RecordBind
#define qglBegin RecordBegin
#define qglEnd RecordEnd
#define qglTexCoord2fv RecordCoordinates
#define qglVertex3fv RecordPoint
#define qglColor3f( r, g, b ) Ignore()
#define qglPushMatrix Ignore
#define qglPopMatrix Ignore
#define qglTranslatef( x, y, z ) Ignore()
#define qglDepthRange( n, f ) Ignore()
#define qglLoadMatrixf( m ) Ignore()
#define GL_State( state ) Ignore()
#include "renderer/tr_sky.c"

/* Copies of the vertices and triangles, put back after each `sky`. */
static vec4_t skyPoints[SHADER_MAX_VERTEXES];
static vec2_t skyCoordinates[SHADER_MAX_VERTEXES][2];
static glIndex_t skyIndexes[SHADER_MAX_INDEXES];
static int skyVertexCount, skyIndexCount;

static float SkyNumber( const char *text ) { return strtof( text, NULL ); }

/* Clips the triangles, makes the far box and the clouds, and writes them. */
static void Sky( char **field ) {
	shader_t *shader;
	int i;

	shader = Id_FindShader( field[1], LIGHTMAP_NONE, qtrue );
	skyVertexCount = tess.numVertexes;
	skyIndexCount = tess.numIndexes;
	Com_Memcpy( skyPoints, tess.xyz, sizeof( skyPoints ) );
	Com_Memcpy( skyCoordinates, tess.texCoords, sizeof( skyCoordinates ) );
	Com_Memcpy( skyIndexes, tess.indexes, sizeof( skyIndexes ) );
	tess.shader = shader;
	tess.xstages = shader->stages;
	RB_ClipSkyPolygons( &tess );
	for ( i = 0; i < 6; i++ ) {
		WriteFormatted( "skybounds", "%d %08x %08x %08x %08x", i, Bits( sky_mins[0][i] ), Bits( sky_mins[1][i] ),
			Bits( sky_maxs[0][i] ), Bits( sky_maxs[1][i] ) );
	}
	if ( shader->sky.outerbox[0] && shader->sky.outerbox[0] != tr.defaultImage ) {
		DrawSkyBox( shader );
	}
	R_BuildCloudData( &tess );
	WriteFormatted( "clouds", "%d %d", tess.numVertexes, tess.numIndexes );
	for ( i = 0; i < tess.numVertexes; i++ ) {
		WriteFormatted( "point", "%d %08x %08x %08x %08x %08x", i, Bits( tess.xyz[i][0] ), Bits( tess.xyz[i][1] ),
			Bits( tess.xyz[i][2] ), Bits( tess.texCoords[i][0][0] ), Bits( tess.texCoords[i][0][1] ) );
	}
	for ( i = 0; i + 2 < tess.numIndexes; i += 3 ) {
		WriteFormatted( "index", "%d %d %d", tess.indexes[i], tess.indexes[i + 1], tess.indexes[i + 2] );
	}
	tess.numVertexes = skyVertexCount;
	tess.numIndexes = skyIndexCount;
	Com_Memcpy( tess.xyz, skyPoints, sizeof( skyPoints ) );
	Com_Memcpy( tess.texCoords, skyCoordinates, sizeof( skyCoordinates ) );
	Com_Memcpy( tess.indexes, skyIndexes, sizeof( skyIndexes ) );
}

int RunSkyStep( int count, char **field ) {
	int i, side;

	if ( !strcmp( field[0], "skyview" ) ) {
		for ( i = 0; i < 3; i++ ) {
			backEnd.viewParms.or.origin[i] = SkyNumber( field[1 + i] );
		}
		backEnd.viewParms.zFar = SkyNumber( field[4] );
	} else if ( !strcmp( field[0], "sky" ) ) {
		Sky( field );
	} else if ( !strcmp( field[0], "cloudtable" ) ) {
		Id_FindShader( field[1], LIGHTMAP_NONE, qtrue );
		side = atoi( field[2] );
		for ( i = 0; i < ( SKY_SUBDIVISIONS + 1 ) * ( SKY_SUBDIVISIONS + 1 ); i++ ) {
			WriteFormatted( "cloud", "%d %08x %08x", i, Bits( s_cloudTexCoords[side][0][i][0] ),
				Bits( s_cloudTexCoords[side][0][i][1] ) );
		}
	} else {
		return 0;
	}
	return 1;
}
