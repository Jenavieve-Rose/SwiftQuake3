/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: material scripts. It includes id's tr_shader.c to reach its parser.

A material is written as ParseShader leaves it, before FinishShader works out what the GPU needs.
*/
#include "assets.h"

#define R_FindShader Id_FindShader
#define RE_RegisterShaderNoMip Id_RegisterShaderNoMip
#include "renderer/tr_shader.c"

extern jmp_buf abortframe;

static image_t whiteImage = { "*white" }, defaultImage = { "*default" }, filmImage = { "*film" };
static image_t lightmapImage = { "*lightmap" };

void R_InitSkyTexCoords( float cloudHeight ) {}

/* Stands in for tr_image.c's: it answers as that does, but keeps only the name and the flags. The shader steps
   (assets_shaders.c) use id's own. */
image_t *R_FindImageFile( const char *name, qboolean mipmap, qboolean allowPicmip, int glWrapClampMode ) {
	static const char *builtIn[] = { "*default", "*white", "*identityLight", "*scratch", "*dlight", "*fog" };
	image_t *image;
	int index, isBuiltIn = 0;

	if ( usesIdImages ) {
		return Id_FindImageFile( name, mipmap, allowPicmip, glWrapClampMode );
	}
	for ( index = 0; index < 6; index++ ) {
		isBuiltIn |= !strcmp( name, builtIn[index] );
	}
	if ( !isBuiltIn && !ImageLoads( name ) ) {
		return NULL;
	}
	image = calloc( 1, sizeof( *image ) );
	Q_strncpyz( image->imgName, name, sizeof( image->imgName ) );
	image->mipmap = mipmap;
	image->allowPicmip = allowPicmip;
	image->wrapClampMode = glWrapClampMode;
	return image;
}

static const char *ImageText( const image_t *image ) {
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

static const char *WaveText( const waveForm_t *wave ) {
	static char text[64];

	sprintf( text, "%d %08x %08x %08x %08x", wave->func, Bits( wave->base ), Bits( wave->amplitude ),
		Bits( wave->phase ), Bits( wave->frequency ) );
	return text;
}

static void WriteDeform( const deformStage_t *deform ) {
	const waveForm_t *wave = &deform->deformationWave;

	switch ( deform->deformation ) {
	case DEFORM_WAVE:
		WriteFormatted( "deform", "wave %08x %s", Bits( deform->deformationSpread ), WaveText( wave ) );
		break;
	case DEFORM_NORMALS:
		WriteFormatted( "deform", "normals %08x %08x", Bits( wave->amplitude ), Bits( wave->frequency ) );
		break;
	case DEFORM_BULGE:
		WriteFormatted( "deform", "bulge %08x %08x %08x", Bits( deform->bulgeWidth ), Bits( deform->bulgeHeight ),
			Bits( deform->bulgeSpeed ) );
		break;
	case DEFORM_MOVE:
		WriteFormatted( "deform", "move %08x %08x %08x %s", Bits( deform->moveVector[0] ),
			Bits( deform->moveVector[1] ), Bits( deform->moveVector[2] ), WaveText( wave ) );
		break;
	default:
		WriteFormatted( "deform", "%d", deform->deformation );
	}
}

static void WriteTextureModifier( const texModInfo_t *modifier ) {
	switch ( modifier->type ) {
	case TMOD_TRANSFORM:
		WriteFormatted( "tcmod", "transform %08x %08x %08x %08x %08x %08x", Bits( modifier->matrix[0][0] ),
			Bits( modifier->matrix[0][1] ), Bits( modifier->matrix[1][0] ), Bits( modifier->matrix[1][1] ),
			Bits( modifier->translate[0] ), Bits( modifier->translate[1] ) );
		break;
	case TMOD_TURBULENT:
		WriteFormatted( "tcmod", "turb %s", WaveText( &modifier->wave ) );
		break;
	case TMOD_SCROLL:
		WriteFormatted( "tcmod", "scroll %08x %08x", Bits( modifier->scroll[0] ), Bits( modifier->scroll[1] ) );
		break;
	case TMOD_SCALE:
		WriteFormatted( "tcmod", "scale %08x %08x", Bits( modifier->scale[0] ), Bits( modifier->scale[1] ) );
		break;
	case TMOD_STRETCH:
		WriteFormatted( "tcmod", "stretch %s", WaveText( &modifier->wave ) );
		break;
	case TMOD_ROTATE:
		WriteFormatted( "tcmod", "rotate %08x", Bits( modifier->rotateSpeed ) );
		break;
	default:
		WriteFormatted( "tcmod", "%d", modifier->type );
	}
}

static void WriteStage( const shaderStage_t *stage ) {
	const textureBundle_t *bundle = &stage->bundle[0];
	int index, imageCount = bundle->numImageAnimations > 1 ? bundle->numImageAnimations : bundle->image[0] != NULL;

	WriteFormatted( "stage", "%08x %d%d", stage->stateBits, stage->isDetail, bundle->isLightmap );
	if ( stage->rgbGen == CGEN_WAVEFORM ) {
		WriteFormatted( "rgb", "wave %s", WaveText( &stage->rgbWave ) );
	} else if ( stage->rgbGen == CGEN_CONST ) {
		WriteFormatted( "rgb", "const %d %d %d", stage->constantColor[0], stage->constantColor[1],
			stage->constantColor[2] );
	} else {
		WriteFormatted( "rgb", "%d", stage->rgbGen );
	}
	if ( stage->alphaGen == AGEN_WAVEFORM ) {
		WriteFormatted( "alpha", "wave %s", WaveText( &stage->alphaWave ) );
	} else if ( stage->alphaGen == AGEN_CONST ) {
		WriteFormatted( "alpha", "const %d", stage->constantColor[3] );
	} else {
		WriteFormatted( "alpha", "%d", stage->alphaGen );
	}
	if ( bundle->tcGen == TCGEN_VECTOR ) {
		WriteFormatted( "tcgen", "vector %08x %08x %08x %08x %08x %08x", Bits( bundle->tcGenVectors[0][0] ),
			Bits( bundle->tcGenVectors[0][1] ), Bits( bundle->tcGenVectors[0][2] ),
			Bits( bundle->tcGenVectors[1][0] ), Bits( bundle->tcGenVectors[1][1] ),
			Bits( bundle->tcGenVectors[1][2] ) );
	} else {
		WriteFormatted( "tcgen", "%d", bundle->tcGen );
	}
	for ( index = 0; index < bundle->numTexMods; index++ ) {
		WriteTextureModifier( &bundle->texMods[index] );
	}
	if ( bundle->isVideoMap ) {
		WriteRow( "film", filmName );
	}
	WriteFormatted( "images", "%d %08x", imageCount, Bits( bundle->imageAnimationSpeed ) );
	for ( index = 0; index < imageCount; index++ ) {
		WriteRow( "image", ImageText( bundle->image[index] ) );
	}
}

static void WriteMaterial( void ) {
	int index;

	WriteFormatted( "general", "%08x %d %08x %08x %08x %08x %d%d", Bits( shader.sort ), shader.cullType,
		shader.surfaceFlags, shader.contentFlags, Bits( shader.portalRange ), Bits( shader.clampTime ),
		shader.polygonOffset, shader.entityMergable );
	WriteFormatted( "fog", "%08x %08x %08x %08x", Bits( shader.fogParms.color[0] ), Bits( shader.fogParms.color[1] ),
		Bits( shader.fogParms.color[2] ), Bits( shader.fogParms.depthForOpaque ) );
	if ( shader.isSky ) {
		WriteFormatted( "sky", "%08x", Bits( shader.sky.cloudHeight ) );
		for ( index = 0; index < 6; index++ ) {
			WriteFormatted( "box", "%s %s", ImageText( shader.sky.outerbox[index] ),
				ImageText( shader.sky.innerbox[index] ) );
		}
	}
	for ( index = 0; index < shader.numDeforms; index++ ) {
		WriteDeform( &shader.deforms[index] );
	}
	for ( index = 0; index < MAX_SHADER_STAGES && stages[index].active; index++ ) {
		WriteStage( &stages[index] );
	}
}

/* The start of R_FindShader, with texMods cleared as well: id leaves there what the last shader wrote. */
static void ParseMaterial( const char *name ) {
	static image_t *lightmaps[1] = { &lightmapImage };
	char *text;
	int index, isUsable;

	tr.whiteImage = &whiteImage;
	tr.defaultImage = &defaultImage;
	tr.scratchImage[0] = &filmImage;
	tr.lightmaps[0] = lightmaps[0];
	memset( &shader, 0, sizeof( shader ) );
	memset( &stages, 0, sizeof( stages ) );
	memset( texMods, 0, sizeof( texMods ) );
	for ( index = 0; index < MAX_SHADER_STAGES; index++ ) {
		stages[index].bundle[0].texMods = texMods[index];
	}
	COM_StripExtension( name, shader.name );
	text = FindShaderInShaderText( shader.name );
	if ( !text ) {
		WriteRow( "material", "none" );
		return;
	}
	VectorSet( tr.sunLight, -1, -1, -1 );
	isUsable = ParseShader( &text );
	WriteRow( "material", isUsable ? "usable" : "unusable" );
	if ( tr.sunLight[0] != -1 ) {
		WriteFormatted( "sun", "%08x %08x %08x %08x %08x %08x", Bits( tr.sunLight[0] ), Bits( tr.sunLight[1] ),
			Bits( tr.sunLight[2] ), Bits( tr.sunDirection[0] ), Bits( tr.sunDirection[1] ),
			Bits( tr.sunDirection[2] ) );
	}
	if ( isUsable ) {
		WriteMaterial();
	}
}

/* Every label that can be found, once, in the order of the text. */
static void ParseAllMaterials( void ) {
	static char seen[8192][MAX_QPATH];
	char *cursor = s_shaderText, *token;
	static int index, count;
	jmp_buf outerFrame;

	while ( 1 ) {
		token = COM_ParseExt( &cursor, qtrue );
		if ( !token[0] ) {
			break;
		}
		for ( index = 0; index < count && Q_stricmp( seen[index], token ); index++ ) {
		}
		if ( index == count && !strchr( token, '.' ) && count < 8192 ) {
			Q_strncpyz( seen[count++], token, MAX_QPATH );
		}
		SkipBracedSection( &cursor );
	}
	/* A material that makes id stop the game ends here, not the whole step. */
	memcpy( outerFrame, abortframe, sizeof( outerFrame ) );
	for ( index = 0; index < count; index++ ) {
		WriteRow( "name", seen[index] );
		if ( !setjmp( abortframe ) ) {
			ParseMaterial( seen[index] );
		}
	}
	memcpy( abortframe, outerFrame, sizeof( outerFrame ) );
}

int RunMaterialStep( int count, char **field ) {
	if ( !strcmp( field[0], "scripts" ) ) {
		muted = 1;
		ScanAndLoadShaderFiles();
		muted = 0;
	} else if ( !strcmp( field[0], "material" ) ) {
		ParseMaterial( field[1] );
	} else if ( !strcmp( field[0], "materials" ) ) {
		ParseAllMaterials();
	} else {
		return 0;
	}
	return 1;
}
