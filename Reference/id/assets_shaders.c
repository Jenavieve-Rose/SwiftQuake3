/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: finished shaders. It runs id's R_InitShaders, R_FindShader, the RE_RegisterShader
calls, R_RemapShader and R_GetShaderByHandle (tr_shader.c, which assets_materials.c includes), with id's own images
(tr_image.c) and OpenGL left out, and writes what FinishShader made of each shader.

The OpenGL of the time had a second texture unit and GL_ADD, so stages collapse as they did for players.
*/
#include "assets.h"

/* tr_shader.c's, renamed where assets_materials.c includes it. */
shader_t *Id_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage );
qhandle_t Id_RegisterShaderNoMip( const char *name );

int usesIdImages;

cvar_t *r_detailTextures;
cvar_t *r_vertexLight;
cvar_t *r_uiFullScreen;
cvar_t *r_ignoreFastPath;
cvar_t *r_printShaders;
cvar_t *r_smp;

/* An empty list of render commands, so that SortNewShader's FixRenderCommandList finds nothing to fix. */
static backEndData_t emptyBackEnd;
backEndData_t *backEndData[SMP_FRAMES] = { &emptyBackEnd, &emptyBackEnd };

static void APIENTRY SelectTexture( GLenum unit ) {}

/* The cvars tr_shader.c reads, with tr_init.c's defaults unless a step `force`d another value first. */
static void PrepareShaders( void ) {
	static int isPrepared;

	if ( isPrepared ) {
		return;
	}
	isPrepared = 1;
	PrepareRenderer();
	PrepareTextures();
	r_detailTextures = Cvar_Get( "r_detailtextures", "1", CVAR_ARCHIVE | CVAR_LATCH );
	r_vertexLight = Cvar_Get( "r_vertexLight", "0", CVAR_ARCHIVE | CVAR_LATCH );
	r_uiFullScreen = Cvar_Get( "r_uifullscreen", "0", 0 );
	r_ignoreFastPath = Cvar_Get( "r_ignoreFastPath", "1", CVAR_ARCHIVE | CVAR_LATCH );
	r_printShaders = Cvar_Get( "r_printShaders", "0", 0 );
	r_smp = Cvar_Get( "r_smp", "0", CVAR_ARCHIVE | CVAR_LATCH );
	qglActiveTextureARB = SelectTexture;
}

/* An image as the material steps write one: a built-in's name, or the name and its mipmap, picmip and clamp. */
static const char *ImageName( const image_t *image ) {
	static char text[8][MAX_QPATH + 16];
	static int next;
	char *line = text[next++ & 7];

	if ( !image ) {
		return "none";
	}
	if ( image->imgName[0] == '*' ) {
		return image->imgName;
	}
	sprintf( line, "%s:%d%d%d", image->imgName, image->mipmap, image->allowPicmip, image->wrapClampMode == GL_CLAMP );
	return line;
}

/* The way a shader is drawn, as ComputeStageIteratorFunc chose it. */
static const char *IteratorName( const shader_t *shader ) {
	if ( shader->optimalStageIteratorFunc == RB_StageIteratorSky ) {
		return "sky";
	}
	if ( shader->optimalStageIteratorFunc == RB_StageIteratorVertexLitTexture ) {
		return "vertexlit";
	}
	if ( shader->optimalStageIteratorFunc == RB_StageIteratorLightmappedMultitexture ) {
		return "multitexture";
	}
	return "generic";
}

static void WriteBundle( int number, const textureBundle_t *bundle ) {
	char images[MAX_IMAGE_ANIMATIONS * ( MAX_QPATH + 17 )] = "";
	int index, count = bundle->numImageAnimations > 1 ? bundle->numImageAnimations : 1;

	for ( index = 0; index < count; index++ ) {
		Q_strcat( images, sizeof( images ), " " );
		Q_strcat( images, sizeof( images ), ImageName( bundle->image[index] ) );
	}
	/* One image and an animation of one draw alike (R_BindAnimatedImage), so the row has the images drawn. */
	WriteFormatted( "bundle", "%d %d %d %d %d %08x %d%s", number, bundle->tcGen, bundle->isLightmap,
		bundle->numTexMods, count, Bits( bundle->imageAnimationSpeed ), bundle->isVideoMap, images );
}

/*
What FinishShader made of a shader. The parts that only ParseShader sets, such as waves, deforms and fog, are in
the material captures already; here only their count or presence.
*/
static void WriteShader( const shader_t *shader ) {
	const shaderStage_t *stage;
	int index;

	WriteFormatted( "shader", "%d %s %d %d%d %08x %d %d %d %d %d %d %s %d %08x %08x %08x %08x %d",
		shader->index, shader->name, shader->lightmapIndex, shader->defaultShader, shader->explicitlyDefined,
		Bits( shader->sort ), shader->cullType, shader->polygonOffset, shader->numUnfoggedPasses,
		shader->multitextureEnv, shader->fogPass, shader->isSky, IteratorName( shader ), shader->numDeforms,
		shader->surfaceFlags, shader->contentFlags, Bits( shader->portalRange ), Bits( shader->clampTime ),
		shader->entityMergable );
	if ( shader->isSky ) {
		WriteFormatted( "sky", "%08x", Bits( shader->sky.cloudHeight ) );
		for ( index = 0; index < 6; index++ ) {
			WriteFormatted( "box", "%s %s", ImageName( shader->sky.outerbox[index] ),
				ImageName( shader->sky.innerbox[index] ) );
		}
	}
	for ( index = 0; index < MAX_SHADER_STAGES && shader->stages[index]; index++ ) {
		stage = shader->stages[index];
		WriteFormatted( "stage", "%d %08x %d %d %d %d", stage->active, stage->stateBits, stage->rgbGen,
			stage->alphaGen, stage->adjustColorsForFog, stage->isDetail );
		WriteBundle( 0, &stage->bundle[0] );
		if ( stage->bundle[1].image[0] ) {
			WriteBundle( 1, &stage->bundle[1] );
		}
	}
}

/* Every shader made since there were `count`. */
static void WriteShadersFrom( int count ) {
	for ( ; count < tr.numShaders; count++ ) {
		WriteShader( tr.shaders[count] );
	}
}

/* Images and shaders from nothing, as R_Init makes them, with `count` lightmaps as R_LoadLightmaps makes them. */
static void InitShaders( int count ) {
	static byte black[2 * 2 * 4];
	int index;

	glConfig.isFullscreen = 1;
	glConfig.colorBits = 32;
	glConfig.maxTextureSize = 16384;
	glConfig.deviceSupportsGamma = 1;
	glConfig.textureCompression = TC_NONE;
	glConfig.hardwareType = GLHW_GENERIC;
	glConfig.driverType = GLDRV_ICD;
	glConfig.textureEnvAddAvailable = qtrue;
	recordsTextures = 0;
	usesIdImages = 1;
	muted = 1;
	tr.numImages = 0;
	R_InitFogTable();
	R_InitImages();
	tr.numLightmaps = count;
	for ( index = 0; index < count; index++ ) {
		tr.lightmaps[index] = R_CreateImage( va( "*lightmap%d", index ), black, 2, 2, qfalse, qfalse, GL_CLAMP );
	}
	R_InitShaders();
	muted = 0;
}

int RunShaderStep( int count, char **field ) {
	int before;
	qhandle_t handle;

	if ( strcmp( field[0], "initshaders" ) && strcmp( field[0], "findshader" ) && strcmp( field[0], "register" )
		&& strcmp( field[0], "remap" ) && strcmp( field[0], "sorted" ) && strcmp( field[0], "handle" ) ) {
		return 0;
	}
	PrepareShaders();
	before = tr.numShaders;
	if ( !strcmp( field[0], "initshaders" ) ) {
		InitShaders( atoi( field[1] ) );
		before = 0;
	} else if ( !strcmp( field[0], "findshader" ) ) {
		WriteFormatted( "found", "%d", Id_FindShader( field[1], atoi( field[2] ), atoi( field[3] ) )->index );
	} else if ( !strcmp( field[0], "register" ) ) {
		if ( !strcmp( field[1], "2d" ) ) {
			handle = RE_RegisterShader( field[2] );
		} else if ( !strcmp( field[1], "nomip" ) ) {
			handle = Id_RegisterShaderNoMip( field[2] );
		} else {
			handle = RE_RegisterShaderLightMap( field[2], atoi( field[3] ) );
		}
		WriteFormatted( "handle", "%d", handle );
	} else if ( !strcmp( field[0], "remap" ) ) {
		R_RemapShader( field[1], field[2], count > 3 ? field[3] : NULL );
		for ( handle = 0; handle < tr.numShaders; handle++ ) {
			if ( tr.shaders[handle]->remappedShader || tr.shaders[handle]->timeOffset ) {
				WriteFormatted( "remapped", "%d %d %08x", handle, tr.shaders[handle]->remappedShader
					? tr.shaders[handle]->remappedShader->index : -1, Bits( tr.shaders[handle]->timeOffset ) );
			}
		}
	} else if ( !strcmp( field[0], "sorted" ) ) {
		for ( handle = 0; handle < tr.numShaders; handle++ ) {
			WriteFormatted( "sorted", "%d %d", tr.sortedShaders[handle]->index, tr.sortedShaders[handle]->sortedIndex );
		}
	} else {
		WriteFormatted( "handle", "%d", R_GetShaderByHandle( atoi( field[1] ) )->index );
	}
	WriteShadersFrom( before );
	return 1;
}
