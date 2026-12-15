/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's stage maths. ComputeColors and ComputeTexCoords (tr_shade.c, with
tr_shade_calc.c and tr_noise.c) run on a shader that R_FindShader finished, over vertices, an entity and a viewer
that the script gives, and every vertex's colour and texture coordinates are written.

Verbs:
  stagelight <overbright bits>                    tr.identityLight and tr.identityLightByte as R_SetColorMappings sets them
  vertex <x y z> <normal> <s t> <lightmap s t> <r g b a>   adds a vertex
  clearvertices                                   removes them all
  entity <r g b a> <s t> <ambient> <directed> <light direction>
  view <x y z> <world x y z>                      the viewer in the entity's space and in the world
  stage <shader> <lightmap index> <time> <stage>  runs one stage at a time in seconds; writes `vertex` rows
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

/* tr_noise.c fills its table from the C library's rand; the capture uses the generator of id's Windows build. */
static unsigned windowsState;
static void WindowsSeed( unsigned seed ) { windowsState = seed; }
static int WindowsRandom( void ) {
	windowsState = windowsState * 214013 + 2531011;
	return ( windowsState >> 16 ) & 0x7fff;
}
#undef RAND_MAX
#define RAND_MAX 0x7fff
#define srand WindowsSeed
#define rand WindowsRandom
#include "renderer/tr_noise.c"
#undef srand
#undef rand
#include "renderer/tr_shade_calc.c"
#include "renderer/tr_shade.c"

shader_t *Id_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage );

static trRefEntity_t entity;

static float Number( const char *text ) { return strtof( text, NULL ); }

/* The function tables, as R_Init (tr_init.c) fills them. */
static void InitFunctionTables( void ) {
	int i;

	for ( i = 0; i < FUNCTABLE_SIZE; i++ )
	{
		tr.sinTable[i]		= sin( DEG2RAD( i * 360.0f / ( ( float ) ( FUNCTABLE_SIZE - 1 ) ) ) );
		tr.squareTable[i]	= ( i < FUNCTABLE_SIZE/2 ) ? 1.0f : -1.0f;
		tr.sawToothTable[i] = (float)i / FUNCTABLE_SIZE;
		tr.inverseSawToothTable[i] = 1.0f - tr.sawToothTable[i];

		if ( i < FUNCTABLE_SIZE / 2 )
		{
			if ( i < FUNCTABLE_SIZE / 4 )
			{
				tr.triangleTable[i] = ( float ) i / ( FUNCTABLE_SIZE / 4 );
			}
			else
			{
				tr.triangleTable[i] = 1.0f - tr.triangleTable[i-FUNCTABLE_SIZE / 4];
			}
		}
		else
		{
			tr.triangleTable[i] = -tr.triangleTable[i-FUNCTABLE_SIZE/2];
		}
	}
	R_NoiseInit();
}

static void PrepareStages( void ) {
	static int isPrepared;

	if ( isPrepared ) {
		return;
	}
	isPrepared = 1;
	InitFunctionTables();
	backEnd.currentEntity = &entity;
	entity.e.shaderRGBA[0] = entity.e.shaderRGBA[1] = entity.e.shaderRGBA[2] = entity.e.shaderRGBA[3] = 255;
}

static void RunStage( char **field ) {
	shader_t *shader;
	shaderStage_t *stage;
	int index, i;

	shader = Id_FindShader( field[1], atoi( field[2] ), qtrue );
	index = atoi( field[4] );
	if ( index >= shader->numUnfoggedPasses || !shader->stages[index] ) {
		WriteRow( "nostage", "" );
		return;
	}
	stage = shader->stages[index];
	tess.shader = shader;
	tess.shaderTime = Number( field[3] );
	/* id keeps what the last stage left; each step here starts from zeros, as the port does. */
	Com_Memset( &tess.svars, 0, sizeof( tess.svars ) );
	ComputeColors( stage );
	ComputeTexCoords( stage );
	for ( i = 0; i < tess.numVertexes; i++ ) {
		WriteFormatted( "vertex", "%d %02x%02x%02x%02x %08x %08x %08x %08x", i, tess.svars.colors[i][0],
			tess.svars.colors[i][1], tess.svars.colors[i][2], tess.svars.colors[i][3],
			Bits( tess.svars.texcoords[0][i][0] ), Bits( tess.svars.texcoords[0][i][1] ),
			Bits( tess.svars.texcoords[1][i][0] ), Bits( tess.svars.texcoords[1][i][1] ) );
	}
}

int RunStageStep( int count, char **field ) {
	int i, n;

	if ( strcmp( field[0], "stagelight" ) && strcmp( field[0], "vertex" ) && strcmp( field[0], "clearvertices" )
		&& strcmp( field[0], "entity" ) && strcmp( field[0], "view" ) && strcmp( field[0], "stage" ) ) {
		return 0;
	}
	PrepareStages();
	if ( !strcmp( field[0], "stagelight" ) ) {
		tr.overbrightBits = atoi( field[1] );
		tr.identityLight = 1.0f / ( 1 << tr.overbrightBits );
		tr.identityLightByte = 255 * tr.identityLight;
	} else if ( !strcmp( field[0], "vertex" ) ) {
		n = tess.numVertexes++;
		for ( i = 0; i < 3; i++ ) {
			tess.xyz[n][i] = Number( field[1 + i] );
			tess.normal[n][i] = Number( field[4 + i] );
		}
		tess.texCoords[n][0][0] = Number( field[7] );
		tess.texCoords[n][0][1] = Number( field[8] );
		tess.texCoords[n][1][0] = Number( field[9] );
		tess.texCoords[n][1][1] = Number( field[10] );
		for ( i = 0; i < 4; i++ ) {
			tess.vertexColors[n][i] = atoi( field[11 + i] );
		}
	} else if ( !strcmp( field[0], "clearvertices" ) ) {
		tess.numVertexes = 0;
	} else if ( !strcmp( field[0], "entity" ) ) {
		for ( i = 0; i < 4; i++ ) {
			entity.e.shaderRGBA[i] = atoi( field[1 + i] );
		}
		entity.e.shaderTexCoord[0] = Number( field[5] );
		entity.e.shaderTexCoord[1] = Number( field[6] );
		for ( i = 0; i < 3; i++ ) {
			entity.ambientLight[i] = Number( field[7 + i] );
			entity.directedLight[i] = Number( field[10 + i] );
			entity.lightDir[i] = Number( field[13 + i] );
		}
		/* R_SetupEntityLighting (tr_light.c). */
		((byte *)&entity.ambientLightInt)[0] = myftol( entity.ambientLight[0] );
		((byte *)&entity.ambientLightInt)[1] = myftol( entity.ambientLight[1] );
		((byte *)&entity.ambientLightInt)[2] = myftol( entity.ambientLight[2] );
		((byte *)&entity.ambientLightInt)[3] = 0xff;
	} else if ( !strcmp( field[0], "view" ) ) {
		for ( i = 0; i < 3; i++ ) {
			backEnd.or.viewOrigin[i] = Number( field[1 + i] );
			backEnd.viewParms.or.origin[i] = Number( field[4 + i] );
		}
	} else {
		RunStage( field );
	}
	return 1;
}
