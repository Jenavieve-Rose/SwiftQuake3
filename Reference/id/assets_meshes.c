/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: mesh models in views of the world. It includes id's tr_mesh.c, whose R_AddMD3Surfaces
chooses a model's level, culls it, lights it and adds its surfaces; assets_view.c's views write what it added.

Verbs:
  registermodel <name>                       RE_RegisterModel
  registerskin <name>                        RE_RegisterSkin
  addmodel <model> <skin> <shader> <x y z> <pitch yaw roll> <frame> <oldframe> <backlerp> <renderfx> <skinnum>
                                             RE_AddRefEntityToScene of an RT_MODEL; a skin or shader of `-` is 0
  lerptag <model> <start> <end> <fraction> <tag>   R_LerpTag
  modelbounds <model>                        R_ModelBounds
  meshpoints                                 RB_SurfaceMesh for each model surface of the last view's list: checksums
                                             of the positions, normals and texture coordinates it made
Models are named, and registered by the step that names them. Numbers are read with strtof, as the Swift test reads
them.
*/
#include "assets.h"
#include "renderer/tr_mesh.c"

cvar_t *r_lodbias;
cvar_t *r_lodscale;
cvar_t *r_shadows;

extern const drawSurf_t *lastDrawSurfs;
extern int lastDrawSurfCount;
int FindMeshSurface( const surfaceType_t *surface, int *model, int *lod, int *number );
void RE_AddRefEntityToScene( const refEntity_t *ent );
qhandle_t RE_RegisterModel( const char *name );
qhandle_t RE_RegisterSkin( const char *name );
int R_LerpTag( orientation_t *tag, qhandle_t handle, int startFrame, int endFrame, float frac, const char *tagName );
void R_ModelBounds( qhandle_t handle, vec3_t mins, vec3_t maxs );
void RB_SurfaceMesh( md3Surface_t *surface );

static float Number( const char *text ) { return strtof( text, NULL ); }

/* tr_init.c's defaults, and models' and skins' shaders found by id's R_FindShader. */
void PrepareMeshes( void ) {
	r_lodbias = Cvar_Get( "r_lodbias", "0", CVAR_ARCHIVE );
	r_lodscale = Cvar_Get( "r_lodscale", "5", CVAR_CHEAT );
	r_shadows = Cvar_Get( "cg_shadows", "1", 0 );
	usesIdShaders = 1;
}

static qhandle_t Model( const char *name ) { return strcmp( name, "-" ) ? RE_RegisterModel( name ) : 0; }

static void AddModel( char **field ) {
	refEntity_t entity;
	vec3_t angles;

	Com_Memset( &entity, 0, sizeof( entity ) );
	entity.reType = RT_MODEL;
	entity.hModel = Model( field[0] );
	entity.customSkin = strcmp( field[1], "-" ) ? RE_RegisterSkin( field[1] ) : 0;
	entity.customShader = strcmp( field[2], "-" ) ? RE_RegisterShader( field[2] ) : 0;
	entity.origin[0] = Number( field[3] );
	entity.origin[1] = Number( field[4] );
	entity.origin[2] = Number( field[5] );
	VectorCopy( entity.origin, entity.oldorigin );
	angles[0] = Number( field[6] );
	angles[1] = Number( field[7] );
	angles[2] = Number( field[8] );
	AnglesToAxis( angles, entity.axis );
	entity.frame = atoi( field[9] );
	entity.oldframe = atoi( field[10] );
	entity.backlerp = Number( field[11] );
	entity.renderfx = atoi( field[12] );
	entity.skinNum = atoi( field[13] );
	entity.shaderRGBA[0] = entity.shaderRGBA[1] = entity.shaderRGBA[2] = entity.shaderRGBA[3] = 255;
	RE_AddRefEntityToScene( &entity );
}

/* What RB_SurfaceMesh made of every model surface in the last view: the entity's frames as the front end left them,
   then checksums of the points' positions, normals (three floats each) and texture coordinates. */
static void WriteMeshPoints( void ) {
	static float packed[SHADER_MAX_VERTEXES * 3];
	int index, vertex, model, lod, number, entityNum, fogNum, dlighted;
	shader_t *shader;

	for ( index = 0; index < lastDrawSurfCount; index++ ) {
		const drawSurf_t *drawSurf = &lastDrawSurfs[index];
		trRefEntity_t *entity;
		unsigned positions, normals;

		if ( *drawSurf->surface != SF_MD3 || !FindMeshSurface( drawSurf->surface, &model, &lod, &number ) ) {
			continue;
		}
		R_DecomposeSort( drawSurf->sort, &entityNum, &shader, &fogNum, &dlighted );
		entity = &tr.refdef.entities[entityNum];
		backEnd.currentEntity = entity;
		tess.numVertexes = 0;
		tess.numIndexes = 0;
		RB_SurfaceMesh( (md3Surface_t *)drawSurf->surface );
		for ( vertex = 0; vertex < tess.numVertexes; vertex++ ) {
			memcpy( &packed[vertex * 3], tess.xyz[vertex], 12 );
		}
		positions = Com_BlockChecksum( packed, tess.numVertexes * 12 );
		for ( vertex = 0; vertex < tess.numVertexes; vertex++ ) {
			memcpy( &packed[vertex * 3], tess.normal[vertex], 12 );
		}
		normals = Com_BlockChecksum( packed, tess.numVertexes * 12 );
		for ( vertex = 0; vertex < tess.numVertexes; vertex++ ) {
			memcpy( &packed[vertex * 2], tess.texCoords[vertex][0], 8 );
		}
		WriteFormatted( "meshpoints", "%d %d %d %d %d %d %d %08x %08x %08x", entityNum, model, lod, number,
			entity->e.frame, entity->e.oldframe, tess.numVertexes, positions, normals,
			Com_BlockChecksum( packed, tess.numVertexes * 8 ) );
	}
	tess.numVertexes = 0;
	tess.numIndexes = 0;
}

int RunMeshStep( int count, char **field ) {
	orientation_t tag;
	vec3_t mins, maxs;
	int found;

	if ( !strcmp( field[0], "registermodel" ) ) {
		WriteFormatted( "model", "%d", RE_RegisterModel( field[1] ) );
	} else if ( !strcmp( field[0], "registerskin" ) ) {
		WriteFormatted( "skin", "%d", RE_RegisterSkin( field[1] ) );
	} else if ( !strcmp( field[0], "addmodel" ) ) {
		AddModel( field + 1 );
	} else if ( !strcmp( field[0], "lerptag" ) ) {
		found = R_LerpTag( &tag, Model( field[1] ), atoi( field[2] ), atoi( field[3] ), Number( field[4] ), field[5] );
		WriteFormatted( "lerptag", "%d %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x %08x", found,
			Bits( tag.origin[0] ), Bits( tag.origin[1] ), Bits( tag.origin[2] ), Bits( tag.axis[0][0] ),
			Bits( tag.axis[0][1] ), Bits( tag.axis[0][2] ), Bits( tag.axis[1][0] ), Bits( tag.axis[1][1] ),
			Bits( tag.axis[1][2] ), Bits( tag.axis[2][0] ), Bits( tag.axis[2][1] ), Bits( tag.axis[2][2] ) );
	} else if ( !strcmp( field[0], "modelbounds" ) ) {
		R_ModelBounds( Model( field[1] ), mins, maxs );
		WriteFormatted( "modelbounds", "%08x %08x %08x %08x %08x %08x", Bits( mins[0] ), Bits( mins[1] ),
			Bits( mins[2] ), Bits( maxs[0] ), Bits( maxs[1] ), Bits( maxs[2] ) );
	} else if ( !strcmp( field[0], "meshpoints" ) ) {
		WriteMeshPoints();
	} else {
		return 0;
	}
	return 1;
}
