/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the world. It includes id's world loading (tr_bsp.c, tr_curve.c), visibility and
culling (tr_world.c), the view and its sorted list of surfaces (tr_main.c, tr_scene.c) and the light grid
(tr_light.c), and the marks' fragments (tr_marks.c), and writes what they made. assets_view.c has the verbs for views, entities and lights.

Verbs:
  worldinit                      the default model and an empty scene, after `initshaders 0` (assets_shaders.c)
  loadworld <map>                RE_LoadWorldMap, then every lightmap, fog, surface, node and the light grid
  tessellate <surface> <x y z> <forward x y z>   RB_SurfaceGrid for a viewer at a place looking along a direction
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

shader_t *Id_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage );

/* tr_bsp.c looks shaders up by the name assets_materials.c gave tr_shader.c's R_FindShader. */
#define R_FindShader Id_FindShader
#include "renderer/tr_bsp.c"
#undef R_FindShader
#include "renderer/tr_curve.c"
#include "renderer/tr_world.c"
#include "renderer/tr_light.c"
#include "renderer/tr_main.c"
#include "renderer/tr_scene.c"
#include "renderer/tr_marks.c"

void R_ModelInit( void );
void R_InitSkins( void );

/* The cvars these files read, with tr_init.c's defaults unless a step `force`d another value first. */
cvar_t *r_ambientScale;
cvar_t *r_debugLight;
cvar_t *r_debugSurface;
cvar_t *r_directedScale;
cvar_t *r_drawentities;
cvar_t *r_drawworld;
cvar_t *r_dynamiclight;
cvar_t *r_facePlaneCull;
cvar_t *r_fastsky;
cvar_t *r_fullbright;
cvar_t *r_lightmap;
cvar_t *r_lockpvs;
cvar_t *r_mapOverBrightBits;
cvar_t *r_nocull;
cvar_t *r_nocurves;
cvar_t *r_noportals;
cvar_t *r_norefresh;
cvar_t *r_novis;
cvar_t *r_portalOnly;
cvar_t *r_showcluster;
cvar_t *r_singleShader;
cvar_t *r_subdivisions;
cvar_t *r_znear;
cvar_t *r_lodCurveError;
cvar_t *r_debugSort;
cvar_t *r_showtris;
cvar_t *r_shownormals;

/* The renderer's polygons, as R_Init allocates them. */
/* tr_init.c's limits, which R_Init sets from r_maxpolys and r_maxpolyverts, at their minimums. */
int max_polys = MAX_POLYS;
int max_polyverts = MAX_POLYVERTS;
static srfPoly_t scenePolys[MAX_POLYS];
static polyVert_t scenePolyVerts[MAX_POLYVERTS];

void GLimp_LogComment( char *comment ) {}

static int Milliseconds( void ) { return 0; }

static float Number( const char *text ) { return strtof( text, NULL ); }

static void PrepareWorld( void ) {
	static int isPrepared;

	if ( isPrepared ) {
		return;
	}
	isPrepared = 1;
	r_ambientScale = Cvar_Get( "r_ambientScale", "0.6", CVAR_CHEAT );
	r_debugLight = Cvar_Get( "r_debuglight", "0", CVAR_TEMP );
	r_debugSurface = Cvar_Get( "r_debugSurface", "0", CVAR_CHEAT );
	r_directedScale = Cvar_Get( "r_directedScale", "1", CVAR_CHEAT );
	r_drawentities = Cvar_Get( "r_drawentities", "1", CVAR_CHEAT );
	r_drawworld = Cvar_Get( "r_drawworld", "1", CVAR_CHEAT );
	r_dynamiclight = Cvar_Get( "r_dynamiclight", "1", CVAR_ARCHIVE );
	r_facePlaneCull = Cvar_Get( "r_facePlaneCull", "1", CVAR_ARCHIVE );
	r_fastsky = Cvar_Get( "r_fastsky", "0", CVAR_ARCHIVE );
	r_fullbright = Cvar_Get( "r_fullbright", "0", CVAR_LATCH | CVAR_CHEAT );
	r_lightmap = Cvar_Get( "r_lightmap", "0", 0 );
	r_lockpvs = Cvar_Get( "r_lockpvs", "0", CVAR_CHEAT );
	r_mapOverBrightBits = Cvar_Get( "r_mapOverBrightBits", "2", CVAR_LATCH );
	r_nocull = Cvar_Get( "r_nocull", "0", CVAR_CHEAT );
	r_nocurves = Cvar_Get( "r_nocurves", "0", CVAR_CHEAT );
	r_noportals = Cvar_Get( "r_noportals", "0", CVAR_CHEAT );
	r_norefresh = Cvar_Get( "r_norefresh", "0", CVAR_CHEAT );
	r_novis = Cvar_Get( "r_novis", "0", CVAR_CHEAT );
	r_portalOnly = Cvar_Get( "r_portalOnly", "0", CVAR_CHEAT );
	r_showcluster = Cvar_Get( "r_showcluster", "0", CVAR_CHEAT );
	r_singleShader = Cvar_Get( "r_singleShader", "0", CVAR_CHEAT | CVAR_LATCH );
	r_subdivisions = Cvar_Get( "r_subdivisions", "4", CVAR_ARCHIVE | CVAR_LATCH );
	r_znear = Cvar_Get( "r_znear", "4", CVAR_CHEAT );
	r_lodCurveError = Cvar_Get( "r_lodCurveError", "250", CVAR_ARCHIVE | CVAR_CHEAT );
	r_debugSort = Cvar_Get( "r_debugSort", "0", CVAR_CHEAT );
	r_showtris = Cvar_Get( "r_showtris", "0", CVAR_CHEAT );
	r_shownormals = Cvar_Get( "r_shownormals", "0", CVAR_CHEAT );
	ri.Milliseconds = Milliseconds;
	PrepareMeshes();
	backEndData[0]->polys = scenePolys;
	backEndData[0]->polyVerts = scenePolyVerts;
}

/* The default model and an empty scene, after `initshaders` made images and shaders as R_Init does. */
static void InitWorld( void ) {
	glConfig.vidWidth = 640;
	glConfig.vidHeight = 480;
	R_ModelInit();
	R_InitSkins();
	tr.registered = qtrue;
	tr.worldMapLoaded = qfalse;
	tr.world = NULL;
	tr.externalVisData = NULL;
	tr.viewCount = tr.visCount = tr.frameCount = tr.sceneCount = tr.frameSceneNum = 0;
	R_ToggleSmpFrame();
}

/* A vertex: position, texture and lightmap coordinates, normal, then colour. */
static void WriteVertex( const char *label, const drawVert_t *vertex ) {
	WriteFormatted( label, "%08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %02x%02x%02x%02x",
		Bits( vertex->xyz[0] ), Bits( vertex->xyz[1] ), Bits( vertex->xyz[2] ), Bits( vertex->st[0] ),
		Bits( vertex->st[1] ), Bits( vertex->lightmap[0] ), Bits( vertex->lightmap[1] ), Bits( vertex->normal[0] ),
		Bits( vertex->normal[1] ), Bits( vertex->normal[2] ), vertex->color[0], vertex->color[1], vertex->color[2],
		vertex->color[3] );
}

static void WriteIndexes( const int *indexes, int count ) {
	static char text[200000];
	int index, length = 0;

	text[0] = 0;
	for ( index = 0; index < count && length < (int)sizeof( text ) - 16; index++ ) {
		length += sprintf( text + length, index ? " %d" : "%d", indexes[index] );
	}
	WriteRow( "indexes", text );
}

static void WriteFloats( const char *label, const float *values, int count ) {
	static char text[200000];
	int index, length = 0;

	text[0] = 0;
	for ( index = 0; index < count; index++ ) {
		length += sprintf( text + length, index ? " %08x" : "%08x", Bits( values[index] ) );
	}
	WriteRow( label, text );
}

static void WriteSurface( int number, const msurface_t *surface ) {
	const srfSurfaceFace_t *face;
	const srfGridMesh_t *grid;
	const srfTriangles_t *triangles;
	const srfFlare_t *flare;
	drawVert_t vertex;
	int index;

	WriteFormatted( "surface", "%d %d %s %d %d", number, *surface->data, surface->shader->name,
		surface->shader->lightmapIndex, surface->fogIndex );
	switch ( *surface->data ) {
	case SF_FACE:
		face = (const srfSurfaceFace_t *)surface->data;
		WriteFormatted( "face", "%08x %08x %08x %08x %d %d %d %d", Bits( face->plane.normal[0] ),
			Bits( face->plane.normal[1] ), Bits( face->plane.normal[2] ), Bits( face->plane.dist ), face->plane.type,
			face->plane.signbits, face->numPoints, face->numIndices );
		for ( index = 0; index < face->numPoints; index++ ) {
			Com_Memset( &vertex, 0, sizeof( vertex ) );
			VectorCopy( face->points[index], vertex.xyz );
			vertex.st[0] = face->points[index][3];
			vertex.st[1] = face->points[index][4];
			vertex.lightmap[0] = face->points[index][5];
			vertex.lightmap[1] = face->points[index][6];
			VectorCopy( face->plane.normal, vertex.normal );
			memcpy( vertex.color, &face->points[index][7], 4 );
			WriteVertex( "point", &vertex );
		}
		WriteIndexes( (const int *)( (const byte *)face + face->ofsIndices ), face->numIndices );
		break;
	case SF_GRID:
		grid = (const srfGridMesh_t *)surface->data;
		WriteFormatted( "grid", "%d %d %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x",
			grid->width, grid->height, Bits( grid->meshBounds[0][0] ), Bits( grid->meshBounds[0][1] ),
			Bits( grid->meshBounds[0][2] ), Bits( grid->meshBounds[1][0] ), Bits( grid->meshBounds[1][1] ),
			Bits( grid->meshBounds[1][2] ), Bits( grid->localOrigin[0] ), Bits( grid->localOrigin[1] ),
			Bits( grid->localOrigin[2] ), Bits( grid->meshRadius ), Bits( grid->lodOrigin[0] ),
			Bits( grid->lodOrigin[1] ), Bits( grid->lodOrigin[2] ), Bits( grid->lodRadius ), grid->lodFixed );
		WriteFloats( "widtherror", grid->widthLodError, grid->width );
		WriteFloats( "heighterror", grid->heightLodError, grid->height );
		for ( index = 0; index < grid->width * grid->height; index++ ) {
			WriteVertex( "vertex", &grid->verts[index] );
		}
		break;
	case SF_TRIANGLES:
		triangles = (const srfTriangles_t *)surface->data;
		WriteFormatted( "triangles", "%d %d %08x %08x %08x %08x %08x %08x", triangles->numVerts,
			triangles->numIndexes, Bits( triangles->bounds[0][0] ), Bits( triangles->bounds[0][1] ),
			Bits( triangles->bounds[0][2] ), Bits( triangles->bounds[1][0] ), Bits( triangles->bounds[1][1] ),
			Bits( triangles->bounds[1][2] ) );
		for ( index = 0; index < triangles->numVerts; index++ ) {
			WriteVertex( "vertex", &triangles->verts[index] );
		}
		WriteIndexes( triangles->indexes, triangles->numIndexes );
		break;
	case SF_FLARE:
		flare = (const srfFlare_t *)surface->data;
		WriteFormatted( "flare", "%08x %08x %08x %08x %08x %08x %08x %08x %08x", Bits( flare->origin[0] ),
			Bits( flare->origin[1] ), Bits( flare->origin[2] ), Bits( flare->color[0] ), Bits( flare->color[1] ),
			Bits( flare->color[2] ), Bits( flare->normal[0] ), Bits( flare->normal[1] ), Bits( flare->normal[2] ) );
		break;
	default:
		break;
	}
}

/* The lightmaps as R_LoadLightmaps shifts them before R_CreateImage, from the file again. */
static void WriteLightmaps( const char *name ) {
	byte *buffer, *source, image[LIGHTMAP_SIZE * LIGHTMAP_SIZE * 4];
	dheader_t *header;
	int count, index, texel;

	if ( r_vertexLight->integer || r_lightmap->integer == 2 ) {
		return;
	}
	ri.FS_ReadFile( name, (void **)&buffer );
	header = (dheader_t *)buffer;
	count = header->lumps[LUMP_LIGHTMAPS].filelen / ( LIGHTMAP_SIZE * LIGHTMAP_SIZE * 3 );
	for ( index = 0; index < count; index++ ) {
		source = buffer + header->lumps[LUMP_LIGHTMAPS].fileofs + index * LIGHTMAP_SIZE * LIGHTMAP_SIZE * 3;
		for ( texel = 0; texel < LIGHTMAP_SIZE * LIGHTMAP_SIZE; texel++ ) {
			R_ColorShiftLightingBytes( &source[texel * 3], &image[texel * 4] );
			image[texel * 4 + 3] = 255;
		}
		WriteFormatted( "lightmap", "%d %s %08x", index, tr.lightmaps[index]->imgName,
			Com_BlockChecksum( image, sizeof( image ) ) );
	}
	ri.FS_FreeFile( buffer );
}

static void WriteWorld( const char *name ) {
	const world_t *world = &s_worldData;
	const mnode_t *node;
	int index, points;

	WriteLightmaps( name );
	WriteFormatted( "world", "%d %d %d %d %d %d %d %d %d", world->numShaders, tr.numLightmaps, world->numfogs,
		world->numsurfaces, world->nummarksurfaces, world->numnodes, world->numDecisionNodes, world->numClusters,
		world->clusterBytes );
	for ( index = 1; index < world->numfogs; index++ ) {
		WriteFormatted( "fog", "%d %d %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %d %08x %08x %08x %08x",
			index, world->fogs[index].originalBrushNumber, Bits( world->fogs[index].bounds[0][0] ),
			Bits( world->fogs[index].bounds[0][1] ), Bits( world->fogs[index].bounds[0][2] ),
			Bits( world->fogs[index].bounds[1][0] ), Bits( world->fogs[index].bounds[1][1] ),
			Bits( world->fogs[index].bounds[1][2] ), world->fogs[index].colorInt,
			Bits( world->fogs[index].tcScale ), Bits( world->fogs[index].parms.color[0] ),
			Bits( world->fogs[index].parms.color[1] ), Bits( world->fogs[index].parms.depthForOpaque ),
			world->fogs[index].hasSurface, Bits( world->fogs[index].surface[0] ), Bits( world->fogs[index].surface[1] ),
			Bits( world->fogs[index].surface[2] ), Bits( world->fogs[index].surface[3] ) );
	}
	for ( index = 0; index < world->numsurfaces; index++ ) {
		WriteSurface( index, &world->surfaces[index] );
	}
	for ( index = 0; index < world->numnodes; index++ ) {
		node = &world->nodes[index];
		WriteFormatted( "node", "%d %d %d %d %d %08x %08x %08x %08x %08x %08x %d %d %d %d", index, node->contents,
			node->contents == -1 ? (int)( node->plane - world->planes ) : -1,
			node->contents == -1 ? (int)( node->children[0] - world->nodes ) : 0,
			node->contents == -1 ? (int)( node->children[1] - world->nodes ) : 0, Bits( node->mins[0] ),
			Bits( node->mins[1] ), Bits( node->mins[2] ), Bits( node->maxs[0] ), Bits( node->maxs[1] ),
			Bits( node->maxs[2] ), node->cluster, node->area,
			node->contents == -1 ? 0 : (int)( node->firstmarksurface - world->marksurfaces ),
			node->parent ? (int)( node->parent - world->nodes ) : -1 );
	}
	for ( index = 0; index < world->nummarksurfaces; index++ ) {
		WriteFormatted( "mark", "%d", (int)( world->marksurfaces[index] - world->surfaces ) );
	}
	for ( index = 0; index < tr.numModels; index++ ) {
		if ( tr.models[index]->type == MOD_BRUSH ) {
			WriteFormatted( "submodel", "%s %08x %08x %08x %08x %08x %08x %d %d", tr.models[index]->name,
				Bits( tr.models[index]->bmodel->bounds[0][0] ), Bits( tr.models[index]->bmodel->bounds[0][1] ),
				Bits( tr.models[index]->bmodel->bounds[0][2] ), Bits( tr.models[index]->bmodel->bounds[1][0] ),
				Bits( tr.models[index]->bmodel->bounds[1][1] ), Bits( tr.models[index]->bmodel->bounds[1][2] ),
				(int)( tr.models[index]->bmodel->firstSurface - world->surfaces ),
				tr.models[index]->bmodel->numSurfaces );
		}
	}
	if ( world->lightGridData ) {
		WriteFormatted( "lightgrid", "%08x %08x %08x %08x %08x %08x %08x %08x %08x %d %d %d",
			Bits( world->lightGridOrigin[0] ), Bits( world->lightGridOrigin[1] ), Bits( world->lightGridOrigin[2] ),
			Bits( world->lightGridSize[0] ), Bits( world->lightGridSize[1] ), Bits( world->lightGridSize[2] ),
			Bits( world->lightGridInverseSize[0] ), Bits( world->lightGridInverseSize[1] ),
			Bits( world->lightGridInverseSize[2] ), world->lightGridBounds[0], world->lightGridBounds[1],
			world->lightGridBounds[2] );
		points = world->lightGridBounds[0] * world->lightGridBounds[1] * world->lightGridBounds[2];
		WriteFormatted( "gridpoints", "%d %08x", points, Com_BlockChecksum( world->lightGridData, points * 8 ) );
	}
	for ( index = 0; index < tr.numShaders; index++ ) {
		if ( tr.shaders[index]->remappedShader ) {
			WriteFormatted( "remapped", "%s %d %s", tr.shaders[index]->name, tr.shaders[index]->lightmapIndex,
				tr.shaders[index]->remappedShader->name );
		}
	}
}

/* The stage iterator of the shader `tessellate` draws with: the chunk RB_SurfaceGrid filled. */
static void WriteTessellation( void ) {
	drawVert_t vertex;
	int index;

	WriteFormatted( "chunk", "%d %d", tess.numVertexes, tess.numIndexes );
	for ( index = 0; index < tess.numVertexes; index++ ) {
		VectorCopy( tess.xyz[index], vertex.xyz );
		vertex.st[0] = tess.texCoords[index][0][0];
		vertex.st[1] = tess.texCoords[index][0][1];
		vertex.lightmap[0] = tess.texCoords[index][1][0];
		vertex.lightmap[1] = tess.texCoords[index][1][1];
		VectorCopy( tess.normal[index], vertex.normal );
		memcpy( vertex.color, tess.vertexColors[index], 4 );
		WriteVertex( "vertex", &vertex );
	}
	WriteIndexes( (const int *)tess.indexes, tess.numIndexes );
}

/* RB_SurfaceGrid for a viewer; every chunk it ends is written. */
static void Tessellate( int number, char **field ) {
	static shader_t capture;
	msurface_t *surface = &s_worldData.surfaces[number];

	if ( *surface->data != SF_GRID ) {
		WriteRow( "error", "not a grid" );
		return;
	}
	Com_Memset( &backEnd.or, 0, sizeof( backEnd.or ) );
	AxisClear( backEnd.or.axis );
	Com_Memset( &backEnd.viewParms, 0, sizeof( backEnd.viewParms ) );
	backEnd.viewParms.or.origin[0] = Number( field[0] );
	backEnd.viewParms.or.origin[1] = Number( field[1] );
	backEnd.viewParms.or.origin[2] = Number( field[2] );
	backEnd.viewParms.or.axis[0][0] = Number( field[3] );
	backEnd.viewParms.or.axis[0][1] = Number( field[4] );
	backEnd.viewParms.or.axis[0][2] = Number( field[5] );
	capture.needsNormal = qtrue;
	capture.optimalStageIteratorFunc = WriteTessellation;
	RB_BeginSurface( &capture, 0 );
	RB_SurfaceGrid( (srfGridMesh_t *)surface->data );
	RB_EndSurface();
}

/*
R_SetupEntityLightingGrid reads up to a step past the grid's last point on every axis, which in id's hunk is
whatever was allocated next. The capture moves the grid into zeros, which the port reads there
(Reference/DIFFERENCES.md).
*/
static void PadLightGrid( void ) {
	world_t *world = &s_worldData;
	int points, past;
	byte *padded;

	if ( !world->lightGridData ) {
		return;
	}
	points = world->lightGridBounds[0] * world->lightGridBounds[1] * world->lightGridBounds[2];
	past = 8 * ( 1 + world->lightGridBounds[0] + world->lightGridBounds[0] * world->lightGridBounds[1] ) + 64;
	padded = calloc( 1, points * 8 + past );
	memcpy( padded, world->lightGridData, points * 8 );
	world->lightGridData = padded;
}

int RunRenderWorldStep( int count, char **field ) {
	if ( strcmp( field[0], "worldinit" ) && strcmp( field[0], "loadworld" ) && strcmp( field[0], "tessellate" ) ) {
		return RunViewStep( count, field );
	}
	PrepareWorld();
	if ( !strcmp( field[0], "worldinit" ) ) {
		InitWorld();
	} else if ( !strcmp( field[0], "loadworld" ) ) {
		tr.worldMapLoaded = qfalse;
		RE_LoadWorldMap( field[1] );
		PadLightGrid();
		WriteWorld( field[1] );
	} else {
		Tessellate( atoi( field[1] ), field + 2 );
	}
	return 1;
}
