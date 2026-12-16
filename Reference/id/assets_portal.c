/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's portals. R_GetPortalOrientations (tr_main.c) matches a portal surface's plane
with a portal entity and makes the surface's and camera's frames; then the view is carried through them as
R_MirrorViewBySurface does, with R_MirrorPoint and R_MirrorVector.

Verbs:
  portalentity <origin> <old origin> <forward> <left> <up> <frame> <old frame> <skin>
                                adds an RT_PORTALSURFACE entity to tr.refdef
  portalmodel <origin> <forward> <left> <up>
                                adds a model entity whose surfaces are on it
  portalclear                   empties tr.refdef's entities
  portalview <origin> <forward> <left> <up> <time>
                                tr.viewParms.or and tr.refdef.time
  portal <normal> <dist> <entity>
                                a face with that plane, on the world (-1) or entity <entity>: writes `portal` with
                                whether a portal entity matched, then `frame` rows for the surface and camera,
                                `pvs`, and `view` rows with the carried origin, axes and portal plane
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

qboolean R_GetPortalOrientations( drawSurf_t *drawSurf, int entityNum, orientation_t *surface, orientation_t *camera,
	vec3_t pvsOrigin, qboolean *mirror );
void R_MirrorPoint( vec3_t in, orientation_t *surface, orientation_t *camera, vec3_t out );
void R_MirrorVector( vec3_t in, orientation_t *surface, orientation_t *camera, vec3_t out );

static float Number( const char *text ) { return strtof( text, NULL ); }

static trRefEntity_t portalEntities[16];

static void ReadPortalVector( char **field, vec3_t out ) {
	int i;

	for ( i = 0; i < 3; i++ ) {
		out[i] = Number( field[i] );
	}
}

static void WriteVector( const char *label, const vec3_t v ) {
	WriteFormatted( label, "%08x %08x %08x", Bits( v[0] ), Bits( v[1] ), Bits( v[2] ) );
}

int RunPortalStep( int count, char **field ) {
	trRefEntity_t *ent;
	srfSurfaceFace_t face;
	drawSurf_t drawSurf;
	orientation_t surface, camera;
	vec3_t pvsOrigin, origin, axis[3], normal;
	qboolean mirror;
	int i;

	if ( strcmp( field[0], "portalentity" ) && strcmp( field[0], "portalmodel" ) && strcmp( field[0], "portalclear" )
		&& strcmp( field[0], "portalview" ) && strcmp( field[0], "portal" ) ) {
		return 0;
	}
	tr.refdef.entities = portalEntities;
	if ( !strcmp( field[0], "portalclear" ) ) {
		tr.refdef.num_entities = 0;
	} else if ( !strcmp( field[0], "portalentity" ) || !strcmp( field[0], "portalmodel" ) ) {
		ent = &portalEntities[tr.refdef.num_entities++];
		Com_Memset( ent, 0, sizeof( *ent ) );
		ReadPortalVector( field + 1, ent->e.origin );
		if ( !strcmp( field[0], "portalmodel" ) ) {
			ent->e.reType = RT_MODEL;
			for ( i = 0; i < 3; i++ ) {
				ReadPortalVector( field + 4 + 3 * i, ent->e.axis[i] );
			}
		} else {
			ent->e.reType = RT_PORTALSURFACE;
			ReadPortalVector( field + 4, ent->e.oldorigin );
			for ( i = 0; i < 3; i++ ) {
				ReadPortalVector( field + 7 + 3 * i, ent->e.axis[i] );
			}
			ent->e.frame = atoi( field[16] );
			ent->e.oldframe = atoi( field[17] );
			ent->e.skinNum = atoi( field[18] );
		}
	} else if ( !strcmp( field[0], "portalview" ) ) {
		ReadPortalVector( field + 1, tr.viewParms.or.origin );
		for ( i = 0; i < 3; i++ ) {
			ReadPortalVector( field + 4 + 3 * i, tr.viewParms.or.axis[i] );
		}
		tr.refdef.time = atoi( field[13] );
	} else {
		Com_Memset( &face, 0, sizeof( face ) );
		face.surfaceType = SF_FACE;
		ReadPortalVector( field + 1, face.plane.normal );
		face.plane.dist = Number( field[4] );
		drawSurf.surface = &face.surfaceType;
		i = atoi( field[5] );
		mirror = qfalse;
		if ( !R_GetPortalOrientations( &drawSurf, i < 0 ? ENTITYNUM_WORLD : i, &surface, &camera, pvsOrigin,
			&mirror ) ) {
			WriteFormatted( "portal", "none" );
			return 1;
		}
		WriteFormatted( "portal", "%s", mirror ? "mirror" : "camera" );
		WriteVector( "surface", surface.origin );
		WriteVector( "surface", surface.axis[0] );
		WriteVector( "surface", surface.axis[1] );
		WriteVector( "surface", surface.axis[2] );
		WriteVector( "camera", camera.origin );
		WriteVector( "camera", camera.axis[0] );
		WriteVector( "camera", camera.axis[1] );
		WriteVector( "camera", camera.axis[2] );
		WriteVector( "pvs", pvsOrigin );
		/* R_MirrorViewBySurface. */
		R_MirrorPoint( tr.viewParms.or.origin, &surface, &camera, origin );
		for ( i = 0; i < 3; i++ ) {
			R_MirrorVector( tr.viewParms.or.axis[i], &surface, &camera, axis[i] );
		}
		VectorSubtract( vec3_origin, camera.axis[0], normal );
		WriteVector( "view", origin );
		WriteVector( "view", axis[0] );
		WriteVector( "view", axis[1] );
		WriteVector( "view", axis[2] );
		WriteVector( "view", normal );
		WriteFormatted( "view", "%08x", Bits( DotProduct( camera.origin, normal ) ) );
	}
	return 1;
}
