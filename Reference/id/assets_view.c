/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: views of the world. A view runs id's RE_RenderScene (tr_scene.c), whose
R_RenderView (tr_main.c) marks the leaves (tr_world.c), adds and culls surfaces and entities and sorts them; the
capture's R_AddDrawSurfCmd writes the sorted list. assets_world.c includes those files and loads the world.

Verbs:
  newframe                                   R_ToggleSmpFrame: no entities, lights or polygons
  clearscene                                 RE_ClearScene
  addentity <type> <model> <shader> <x y z> <pitch yaw roll> <renderfx> <radius>   RE_AddRefEntityToScene
  sprites <count> <shader> <x y z> <spacing>  sprites in rows of 32 from a corner
  light <x y z> <intensity> <r g b> <additive>   RE_AddDynamicLightToScene
  lights <count> <x y z> <spacing> <intensity>   lights in rows of 8 from a corner
  poly <shader> <x y z> <size>               RE_AddPolyToScene: a square facing up
  renderview <x y z> <pitch yaw roll> <fov x> <fov y> <width> <height> <time> <area mask in hex>   RE_RenderScene
  lightpoint <x y z>                         R_LightForPoint
  entitylight <x y z> <pitch yaw roll>       R_SetupEntityLighting for an entity, with the last view's lights
  markfragments <count> <corners> <projection> <max points> <max fragments>   R_MarkFragments: writes `marks` with
                                             the counts, then a `mark` row of each fragment's points
A model or shader of `-` is handle 0. Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

extern int r_numentities, r_numdlights, r_numpolys, r_numpolyverts, r_firstSceneDrawSurf;
extern surfaceType_t entitySurface;
void R_ToggleSmpFrame( void );
void RE_ClearScene( void );
void RE_AddRefEntityToScene( const refEntity_t *ent );
void RE_AddDynamicLightToScene( const vec3_t org, float intensity, float r, float g, float b, int additive );
void RE_AddPolyToScene( qhandle_t hShader, int numVerts, const polyVert_t *verts, int numPolys );
void RE_RenderScene( const refdef_t *fd );
qhandle_t RE_RegisterModel( const char *name );
int R_LightForPoint( vec3_t point, vec3_t ambientLight, vec3_t directedLight, vec3_t lightDir );
void R_SetupEntityLighting( const trRefdef_t *refdef, trRefEntity_t *ent );
int R_MarkFragments( int numPoints, const vec3_t *points, const vec3_t projection, int maxPoints,
	vec3_t pointBuffer, int maxFragments, markFragment_t *fragmentBuffer );

static void Vector( char **field, vec3_t vector );

/* markfragments: id's client game asks for at most 384 points and 128 fragments (cg_marks.c). */
static void MarkFragments( char **field ) {
	vec3_t corners[16], projection, points[384];
	markFragment_t fragments[128];
	int count, maxPoints, maxFragments, found, i, j;
	char text[64 * 384];

	count = atoi( field[0] );
	for ( i = 0; i < count; i++ ) {
		Vector( field + 1 + 3 * i, corners[i] );
	}
	Vector( field + 1 + 3 * count, projection );
	maxPoints = atoi( field[4 + 3 * count] );
	maxFragments = atoi( field[5 + 3 * count] );
	found = R_MarkFragments( count, corners, projection, maxPoints, points[0], maxFragments, fragments );
	WriteFormatted( "marks", "%d %d", found, found ? fragments[found - 1].firstPoint + fragments[found - 1].numPoints : 0 );
	for ( i = 0; i < found; i++ ) {
		text[0] = 0;
		for ( j = 0; j < fragments[i].numPoints; j++ ) {
			float *p = points[fragments[i].firstPoint + j];
			Q_strcat( text, sizeof( text ), va( " %08x %08x %08x", Bits( p[0] ), Bits( p[1] ), Bits( p[2] ) ) );
		}
		WriteFormatted( "mark", "%d %d%s", fragments[i].firstPoint, fragments[i].numPoints, text );
	}
}

static float Number( const char *text ) { return strtof( text, NULL ); }

static void Vector( char **field, vec3_t vector ) {
	vector[0] = Number( field[0] );
	vector[1] = Number( field[1] );
	vector[2] = Number( field[2] );
}

static qhandle_t Shader( const char *name ) { return strcmp( name, "-" ) ? RE_RegisterShader( name ) : 0; }

/* The last view's sorted list, which `meshpoints` reads. */
const drawSurf_t *lastDrawSurfs;
int lastDrawSurfCount;

/* Finds the model, level and surface number of a mesh surface: the first level that holds it, because levels without
   a file of their own point at a coarser one's. Returns 0 when no model has it. */
int FindMeshSurface( const surfaceType_t *surface, int *model, int *lod, int *number ) {
	int index, level, count;

	for ( index = 1; index < tr.numModels; index++ ) {
		model_t *candidate = tr.models[index];

		if ( candidate->type != MOD_MESH ) {
			continue;
		}
		for ( level = 0; level < candidate->numLods; level++ ) {
			md3Header_t *header = candidate->md3[level];
			md3Surface_t *found = (md3Surface_t *)( (byte *)header + header->ofsSurfaces );

			for ( count = 0; count < header->numSurfaces; count++ ) {
				if ( (const surfaceType_t *)found == surface ) {
					*model = index;
					*lod = level;
					*number = count;
					return 1;
				}
				found = (md3Surface_t *)( (byte *)found + found->ofsEnd );
			}
		}
	}
	return 0;
}

/* The surface a draw surface points at: a world surface's number, an entity, a polygon's index or a model's surface. */
static void WriteDrawSurface( const drawSurf_t *drawSurf ) {
	const world_t *world = tr.world;
	int index, model, lod;

	if ( drawSurf->surface == &entitySurface ) {
		WriteFormatted( "draw", "%08x entity 0", drawSurf->sort );
		return;
	}
	if ( *drawSurf->surface == SF_MD3 && FindMeshSurface( drawSurf->surface, &model, &lod, &index ) ) {
		WriteFormatted( "draw", "%08x mesh %d %d %d", drawSurf->sort, model, lod, index );
		return;
	}
	if ( *drawSurf->surface == SF_POLY ) {
		WriteFormatted( "draw", "%08x poly %d", drawSurf->sort,
			(int)( (const srfPoly_t *)drawSurf->surface - backEndData[tr.smpFrame]->polys ) );
		return;
	}
	for ( index = 0; world && index < world->numsurfaces; index++ ) {
		if ( world->surfaces[index].data == drawSurf->surface ) {
			WriteFormatted( "draw", "%08x world %d", drawSurf->sort, index );
			return;
		}
	}
	WriteFormatted( "draw", "%08x unknown %d", drawSurf->sort, *drawSurf->surface );
}

/* Stands in for tr_cmds.c's: the sorted list, and what the view found. */
void R_AddDrawSurfCmd( drawSurf_t *drawSurfs, int numDrawSurfs ) {
	static char text[200000];
	const world_t *world = tr.world;
	int index, length = 0;

	WriteFormatted( "viewparms", "%d %d %08x %08x %08x %08x %08x %08x %08x %d %d", tr.viewParms.isPortal,
		tr.viewCluster, Bits( tr.viewParms.zFar ), Bits( tr.viewParms.visBounds[0][0] ),
		Bits( tr.viewParms.visBounds[0][1] ), Bits( tr.viewParms.visBounds[0][2] ),
		Bits( tr.viewParms.visBounds[1][0] ), Bits( tr.viewParms.visBounds[1][1] ),
		Bits( tr.viewParms.visBounds[1][2] ), tr.refdef.num_dlights, numDrawSurfs );
	text[0] = 0;
	for ( index = world ? world->numDecisionNodes : 0; world && index < world->numnodes; index++ ) {
		if ( world->nodes[index].visframe == tr.visCount && length < (int)sizeof( text ) - 16 ) {
			length += sprintf( text + length, length ? " %d" : "%d", index - world->numDecisionNodes );
		}
	}
	WriteRow( "leaves", text );
	for ( index = 0; index < numDrawSurfs; index++ ) {
		WriteDrawSurface( &drawSurfs[index] );
	}
	lastDrawSurfs = drawSurfs;
	lastDrawSurfCount = numDrawSurfs;
}

static void AddEntity( char **field ) {
	refEntity_t entity;
	vec3_t angles;

	Com_Memset( &entity, 0, sizeof( entity ) );
	entity.reType = atoi( field[0] );
	entity.hModel = strcmp( field[1], "-" ) ? RE_RegisterModel( field[1] ) : 0;
	entity.customShader = Shader( field[2] );
	Vector( field + 3, entity.origin );
	VectorCopy( entity.origin, entity.oldorigin );
	Vector( field + 6, angles );
	AnglesToAxis( angles, entity.axis );
	entity.renderfx = atoi( field[9] );
	entity.radius = Number( field[10] );
	RE_AddRefEntityToScene( &entity );
}

static void AddSprites( char **field ) {
	refEntity_t entity;
	int index, count = atoi( field[0] );
	float spacing = Number( field[5] );
	vec3_t corner;

	Vector( field + 2, corner );
	for ( index = 0; index < count; index++ ) {
		Com_Memset( &entity, 0, sizeof( entity ) );
		entity.reType = RT_SPRITE;
		entity.customShader = Shader( field[1] );
		entity.origin[0] = corner[0] + ( index % 32 ) * spacing;
		entity.origin[1] = corner[1] + ( index / 32 ) * spacing;
		entity.origin[2] = corner[2];
		entity.radius = 8;
		AxisClear( entity.axis );
		RE_AddRefEntityToScene( &entity );
	}
}

static void AddLights( char **field ) {
	int index, count = atoi( field[0] );
	float spacing = Number( field[4] );
	vec3_t corner, origin;

	Vector( field + 1, corner );
	for ( index = 0; index < count; index++ ) {
		origin[0] = corner[0] + ( index % 8 ) * spacing;
		origin[1] = corner[1] + ( index / 8 ) * spacing;
		origin[2] = corner[2];
		RE_AddDynamicLightToScene( origin, Number( field[5] ), 1, 0.5f, 0.25f, index & 1 );
	}
}

static void AddPolygon( char **field ) {
	polyVert_t corners[4];
	float size = Number( field[4] );
	vec3_t centre;
	int index;

	Vector( field + 1, centre );
	Com_Memset( corners, 0, sizeof( corners ) );
	for ( index = 0; index < 4; index++ ) {
		corners[index].xyz[0] = centre[0] + ( ( index == 1 || index == 2 ) ? size : -size );
		corners[index].xyz[1] = centre[1] + ( index >= 2 ? size : -size );
		corners[index].xyz[2] = centre[2];
		corners[index].st[0] = index == 1 || index == 2;
		corners[index].st[1] = index >= 2;
		corners[index].modulate[0] = corners[index].modulate[1] = corners[index].modulate[2] = 255;
		corners[index].modulate[3] = 255;
	}
	RE_AddPolyToScene( Shader( field[0] ), 4, corners, 1 );
}

static void RenderView( char **field ) {
	refdef_t view;
	vec3_t angles;
	const char *mask = field[11];
	int index;

	Com_Memset( &view, 0, sizeof( view ) );
	Vector( field, view.vieworg );
	Vector( field + 3, angles );
	AnglesToAxis( angles, view.viewaxis );
	view.fov_x = Number( field[6] );
	view.fov_y = Number( field[7] );
	view.width = atoi( field[8] );
	view.height = atoi( field[9] );
	view.time = atoi( field[10] );
	for ( index = 0; index < MAX_MAP_AREA_BYTES && mask[index * 2] && mask[index * 2 + 1]; index++ ) {
		char pair[3] = { mask[index * 2], mask[index * 2 + 1], 0 };
		view.areamask[index] = (byte)strtol( pair, NULL, 16 );
	}
	RE_RenderScene( &view );
}

static void WriteLight( const char *label, const vec3_t ambient, const vec3_t directed, const vec3_t direction ) {
	WriteFormatted( label, "%08x %08x %08x %08x %08x %08x %08x %08x %08x", Bits( ambient[0] ), Bits( ambient[1] ),
		Bits( ambient[2] ), Bits( directed[0] ), Bits( directed[1] ), Bits( directed[2] ), Bits( direction[0] ),
		Bits( direction[1] ), Bits( direction[2] ) );
}

static void EntityLight( char **field ) {
	trRefEntity_t entity;
	vec3_t angles;

	Com_Memset( &entity, 0, sizeof( entity ) );
	Vector( field, entity.e.origin );
	Vector( field + 3, angles );
	AnglesToAxis( angles, entity.e.axis );
	R_SetupEntityLighting( &tr.refdef, &entity );
	WriteLight( "entitylight", entity.ambientLight, entity.directedLight, entity.lightDir );
	WriteFormatted( "ambientint", "%08x", entity.ambientLightInt );
}

int RunViewStep( int count, char **field ) {
	vec3_t point, ambient, directed, direction;

	if ( !strcmp( field[0], "newframe" ) ) {
		R_ToggleSmpFrame();
	} else if ( !strcmp( field[0], "clearscene" ) ) {
		RE_ClearScene();
	} else if ( !strcmp( field[0], "addentity" ) ) {
		AddEntity( field + 1 );
	} else if ( !strcmp( field[0], "sprites" ) ) {
		AddSprites( field + 1 );
	} else if ( !strcmp( field[0], "light" ) ) {
		Vector( field + 1, point );
		RE_AddDynamicLightToScene( point, Number( field[4] ), Number( field[5] ), Number( field[6] ),
			Number( field[7] ), atoi( field[8] ) );
	} else if ( !strcmp( field[0], "lights" ) ) {
		AddLights( field + 1 );
	} else if ( !strcmp( field[0], "poly" ) ) {
		AddPolygon( field + 1 );
	} else if ( !strcmp( field[0], "renderview" ) ) {
		RenderView( field + 1 );
	} else if ( !strcmp( field[0], "lightpoint" ) ) {
		Vector( field + 1, point );
		if ( R_LightForPoint( point, ambient, directed, direction ) ) {
			WriteLight( "light", ambient, directed, direction );
		} else {
			WriteRow( "light", "none" );
		}
	} else if ( !strcmp( field[0], "entitylight" ) ) {
		EntityLight( field + 1 );
	} else if ( !strcmp( field[0], "markfragments" ) ) {
		MarkFragments( field + 1 );
	} else {
		return RunMeshStep( count, field );
	}
	return 1;
}
