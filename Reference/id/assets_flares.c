/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: id's flares (tr_flares.c). RB_AddFlare places a flare in a view and keeps it from
frame to frame; RB_RenderFlares fades each by what the depth buffer holds under it and draws the lit ones. The
depth buffer is a table the script fills, read where RB_TestFlare calls qglReadPixels, and each drawn flare's quad
is written where RB_EndSurface would have drawn it. Nothing of it changes how id's code runs: 1.32b never calls
RB_AddFlare, which is why the port adds map flares only with r_flares 1 (Reference/DIFFERENCES.md).

Verbs:
  flareframe                    starts a frame: tr.frameCount++, as RE_BeginFrame
  flareview <origin> <forward> <left> <up> <fov x> <fov y> <viewport x y width height> <portal> <scene>
                                a view with no world (a 2,048-unit far plane): R_SetupProjection and
                                R_RotateForViewer, copied to the back end; writes `flareviewed` with tr.identityLight
  flareadd <surface> <fog> <point> <colour> <normal or -> <time>
                                RB_AddFlare for surface number <surface>; writes `flareadded` with the flare's
                                state, or `none`
  flaredepth <x> <y> <depth>    the depth buffer's value at a pixel; every other pixel holds 1
  flaredepthclear               empties the table
  flarerender <time>            RB_RenderFlares with r_flares 1: writes `flaretest` for each pixel read,
                                `flarequad` for each flare drawn with its points, and then `flare` for each flare
                                kept, in id's order
Numbers are read with strtof, as the Swift test reads them.
*/
#include "assets.h"

cvar_t *r_flares, *r_flareSize, *r_flareFade;

/* The depth buffer: pixels the script set, and their values. */
static int depthCount;
static int depthPixels[256][2];
static float depthValues[256];

static struct {
	qboolean finishCalled;
} flareGlState;

static int recordFog;

/* qglReadPixels of one depth value. */
static void ReadDepth( int x, int y, float *depth ) {
	int i;

	WriteFormatted( "flaretest", "%d %d", x, y );
	*depth = 1;
	for ( i = 0; i < depthCount; i++ ) {
		if ( depthPixels[i][0] == x && depthPixels[i][1] == y ) {
			*depth = depthValues[i];
		}
	}
}

static void RecordBegin( shader_t *shader, int fog ) {
	tess.numVertexes = 0;
	tess.numIndexes = 0;
	recordFog = fog;
}

/* RB_EndSurface: the quad RB_RenderFlare made. */
static void RecordQuad( void ) {
	int i;

	for ( i = 0; i < tess.numVertexes; i++ ) {
		WriteFormatted( "flarequad", "%d %d %08x %08x %08x %08x %08x %d %d %d %d", recordFog, i, Bits( tess.xyz[i][0] ),
			Bits( tess.xyz[i][1] ), Bits( tess.xyz[i][2] ), Bits( tess.texCoords[i][0][0] ),
			Bits( tess.texCoords[i][0][1] ), tess.vertexColors[i][0], tess.vertexColors[i][1],
			tess.vertexColors[i][2], tess.vertexColors[i][3] );
	}
	tess.numVertexes = 0;
	tess.numIndexes = 0;
}

static void FlareIgnore( void ) {}

#define glState flareGlState
#define qglReadPixels( x, y, w, h, format, type, depth ) ReadDepth( x, y, depth )
#define qglDisable( cap ) FlareIgnore()
#define qglPushMatrix FlareIgnore
#define qglPopMatrix FlareIgnore
#define qglLoadIdentity FlareIgnore
#define qglMatrixMode( mode ) FlareIgnore()
#define qglOrtho( l, r, b, t, n, f ) FlareIgnore()
#define RB_BeginSurface RecordBegin
#define RB_EndSurface RecordQuad
#include "renderer/tr_flares.c"
#undef RB_BeginSurface
#undef RB_EndSurface
#undef glState

/* Stand-ins for the surfaces flares belong to: only their addresses matter. */
static int flareSurfaces[1024];

static float FlareNumber( const char *text ) { return strtof( text, NULL ); }

static void ReadFlareVector( char **field, vec3_t out ) {
	int i;

	for ( i = 0; i < 3; i++ ) {
		out[i] = FlareNumber( field[i] );
	}
}

/* Writes a flare's state. A flare just added leaves out drawIntensity, which a reused flare_t still holds from
its last owner until RB_RenderFlares sets it. */
static void WriteFlare( const char *label, flare_t *f ) {
	char intensity[16];

	Com_sprintf( intensity, sizeof( intensity ), "%08x", Bits( f->drawIntensity ) );
	WriteFormatted( label, "%d %d %d %d %d %d %s %d %d %08x %08x %08x %08x %d",
		(int)( (int *)f->surface - flareSurfaces ), f->frameSceneNum, f->inPortal, f->addedFrame, f->visible,
		f->fadeTime, strcmp( label, "flareadded" ) ? intensity : "-", f->windowX, f->windowY, Bits( f->eyeZ ),
		Bits( f->color[0] ), Bits( f->color[1] ), Bits( f->color[2] ), f->fogNum );
}

int RunFlareStep( int count, char **field ) {
	flare_t *f;
	vec3_t point, colour, normal;
	int i;

	if ( strcmp( field[0], "flareframe" ) && strcmp( field[0], "flareview" ) && strcmp( field[0], "flareadd" )
		&& strcmp( field[0], "flaredepth" ) && strcmp( field[0], "flaredepthclear" )
		&& strcmp( field[0], "flarerender" ) ) {
		return 0;
	}
	if ( !r_flares ) {
		r_flares = Cvar_Get( "r_flares", "0", CVAR_ARCHIVE );
		r_flareSize = Cvar_Get( "r_flareSize", "40", CVAR_CHEAT );
		r_flareFade = Cvar_Get( "r_flareFade", "7", CVAR_CHEAT );
		if ( !r_znear ) {
			r_znear = Cvar_Get( "r_znear", "4", CVAR_CHEAT );
		}
		R_ClearFlares();
	}
	if ( !strcmp( field[0], "flareframe" ) ) {
		tr.frameCount++;
	} else if ( !strcmp( field[0], "flareview" ) && count == 21 ) {
		Com_Memset( &tr.viewParms, 0, sizeof( tr.viewParms ) );
		ReadFlareVector( field + 1, tr.viewParms.or.origin );
		for ( i = 0; i < 3; i++ ) {
			ReadFlareVector( field + 4 + 3 * i, tr.viewParms.or.axis[i] );
		}
		tr.refdef.rdflags = RDF_NOWORLDMODEL;
		tr.refdef.fov_x = FlareNumber( field[13] );
		tr.refdef.fov_y = FlareNumber( field[14] );
		tr.viewParms.viewportX = atoi( field[15] );
		tr.viewParms.viewportY = atoi( field[16] );
		tr.viewParms.viewportWidth = atoi( field[17] );
		tr.viewParms.viewportHeight = atoi( field[18] );
		tr.viewParms.isPortal = atoi( field[19] );
		tr.viewParms.frameSceneNum = atoi( field[20] );
		tr.viewParms.frameCount = tr.frameCount;
		R_SetupProjection();
		R_RotateForViewer();
		backEnd.viewParms = tr.viewParms;
		backEnd.or = tr.viewParms.world;
		WriteFormatted( "flareviewed", "%08x", Bits( tr.identityLight ) );
	} else if ( !strcmp( field[0], "flareadd" ) && ( count == 13 || ( count == 11 && !strcmp( field[9], "-" ) ) ) ) {
		ReadFlareVector( field + 3, point );
		ReadFlareVector( field + 6, colour );
		if ( count == 13 ) {
			ReadFlareVector( field + 9, normal );
		}
		backEnd.refdef.time = atoi( field[count - 1] );
		RB_AddFlare( flareSurfaces + atoi( field[1] ), atoi( field[2] ), point, colour, count == 13 ? normal : NULL );
		for ( f = r_activeFlares; f; f = f->next ) {
			if ( f->surface == flareSurfaces + atoi( field[1] ) && f->frameSceneNum == backEnd.viewParms.frameSceneNum
				&& f->inPortal == backEnd.viewParms.isPortal && f->addedFrame == tr.frameCount ) {
				WriteFlare( "flareadded", f );
				break;
			}
		}
		if ( !f ) {
			WriteFormatted( "flareadded", "none" );
		}
	} else if ( !strcmp( field[0], "flaredepth" ) && count == 4 && depthCount < 256 ) {
		depthPixels[depthCount][0] = atoi( field[1] );
		depthPixels[depthCount][1] = atoi( field[2] );
		depthValues[depthCount] = FlareNumber( field[3] );
		depthCount++;
	} else if ( !strcmp( field[0], "flaredepthclear" ) ) {
		depthCount = 0;
	} else if ( !strcmp( field[0], "flarerender" ) && count == 2 ) {
		r_flares->integer = 1;
		backEnd.refdef.time = atoi( field[1] );
		RB_RenderFlares();
		for ( f = r_activeFlares; f; f = f->next ) {
			WriteFlare( "flare", f );
		}
	} else {
		WriteFormatted( "error", "bad %s", field[0] );
	}
	return 1;
}
