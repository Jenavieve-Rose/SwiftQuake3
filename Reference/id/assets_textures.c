/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what id's tr_image.c gives OpenGL. The OpenGL calls it makes are this file's, and
each writes what it was given: every level of every texture, its filters and its wrapping.
*/
#include "assets.h"

cvar_t *r_picmip;
cvar_t *r_roundImagesDown;
cvar_t *r_colorMipLevels;
cvar_t *r_texturebits;
cvar_t *r_overBrightBits;
cvar_t *r_simpleMipMaps;
cvar_t *r_intensity;
cvar_t *r_gamma;

/* The name of an OpenGL number that tr_image.c passes, so that a row says what it means. */
static const char *GLName( int value ) {
	switch ( value ) {
	case 3: return "rgb";
	case 4: return "rgba";
	case GL_RGB8: return "rgb8";
	case GL_RGBA8: return "rgba8";
	case GL_RGB5: return "rgb5";
	case GL_RGBA4: return "rgba4";
	case GL_RGB4_S3TC: return "rgb4_s3tc";
	case GL_NEAREST: return "nearest";
	case GL_LINEAR: return "linear";
	case GL_NEAREST_MIPMAP_NEAREST: return "nearest_mipmap_nearest";
	case GL_LINEAR_MIPMAP_NEAREST: return "linear_mipmap_nearest";
	case GL_NEAREST_MIPMAP_LINEAR: return "nearest_mipmap_linear";
	case GL_LINEAR_MIPMAP_LINEAR: return "linear_mipmap_linear";
	case GL_TEXTURE_MIN_FILTER: return "min";
	case GL_TEXTURE_MAG_FILTER: return "mag";
	case GL_TEXTURE_WRAP_S: return "wrap_s";
	case GL_TEXTURE_WRAP_T: return "wrap_t";
	case GL_REPEAT: return "repeat";
	case GL_CLAMP: return "clamp";
	default: return va( "%d", value );
	}
}

int recordsTextures = 1;

static void APIENTRY CaptureTexImage2D( GLenum target, GLint level, GLint internalformat, GLsizei width,
	GLsizei height, GLint border, GLenum format, GLenum type, const GLvoid *pixels ) {
	if ( !recordsTextures ) {
		return;
	}
	WriteFormatted( "upload", "%d %d %d %s %08x", level, width, height, GLName( internalformat ),
		Com_BlockChecksum( pixels, width * height * 4 ) );
}

static void APIENTRY CaptureTexParameterf( GLenum target, GLenum name, GLfloat value ) {
	if ( !recordsTextures ) {
		return;
	}
	WriteFormatted( "parameter", "%s %s", GLName( name ), GLName( ( int ) value ) );
}

static void APIENTRY CaptureTexParameterfv( GLenum target, GLenum name, const GLfloat *values ) {
	if ( !recordsTextures ) {
		return;
	}
	WriteFormatted( "border", "%g %g %g %g", values[0], values[1], values[2], values[3] );
}

static void APIENTRY IgnoreBindTexture( GLenum target, GLuint texture ) {}

void ( APIENTRY * qglTexImage2D )( GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, const GLvoid * )
	= CaptureTexImage2D;
void ( APIENTRY * qglTexParameterf )( GLenum, GLenum, GLfloat ) = CaptureTexParameterf;
void ( APIENTRY * qglTexParameterfv )( GLenum, GLenum, const GLfloat * ) = CaptureTexParameterfv;
void ( APIENTRY * qglBindTexture )( GLenum, GLuint ) = IgnoreBindTexture;
/* No second texture unit, so lightmaps are made on the first like everything else. */
void ( APIENTRY * qglActiveTextureARB )( GLenum ) = NULL;

void GL_Bind( image_t *image ) {}
void GL_SelectTexture( int unit ) {}
void GL_CheckErrors( void ) {}
void GLimp_SetGamma( unsigned char red[256], unsigned char green[256], unsigned char blue[256] ) {}

/* The cvars tr_image.c reads, with tr_init.c's defaults unless a step `force`d another value first. */
void PrepareTextures( void ) {
	static int isPrepared;

	if ( isPrepared ) {
		return;
	}
	isPrepared = 1;
	ri.Cvar_Get = Cvar_Get;
	ri.Cvar_Set = Cvar_Set;
	r_picmip = Cvar_Get( "r_picmip", "1", CVAR_ARCHIVE | CVAR_LATCH );
	r_roundImagesDown = Cvar_Get( "r_roundImagesDown", "1", CVAR_ARCHIVE | CVAR_LATCH );
	r_colorMipLevels = Cvar_Get( "r_colorMipLevels", "0", CVAR_LATCH );
	r_texturebits = Cvar_Get( "r_texturebits", "0", CVAR_ARCHIVE | CVAR_LATCH );
	r_overBrightBits = Cvar_Get( "r_overBrightBits", "1", CVAR_ARCHIVE | CVAR_LATCH );
	r_simpleMipMaps = Cvar_Get( "r_simpleMipMaps", "1", CVAR_ARCHIVE | CVAR_LATCH );
	r_intensity = Cvar_Get( "r_intensity", "1", CVAR_LATCH );
	r_gamma = Cvar_Get( "r_gamma", "1", CVAR_ARCHIVE );
}

/* The texture a step names: `repeat` or `clamp`. */
static int WrapMode( const char *name ) {
	return !strcmp( name, "clamp" ) ? GL_CLAMP : GL_REPEAT;
}

/* What R_CreateImage kept of an image. */
static void WriteImage( const image_t *image ) {
	WriteFormatted( "image", "%d %s %d %d %d %d %s %d %d %s", image->texnum - 1024, image->imgName, image->width,
		image->height, image->uploadWidth, image->uploadHeight, GLName( image->internalFormat ), image->mipmap,
		image->allowPicmip, GLName( image->wrapClampMode ) );
}

/*
The same pixels as the port's tests make: byte k is bits 13 to 20 of k * 2654435761 + seed * 40503, in 32 bits, and
alpha is 255 when the step asks for an opaque picture.
*/
static byte *Pattern( int width, int height, unsigned seed, qboolean opaque ) {
	byte *pixels;
	unsigned index;

	pixels = malloc( width * height * 4 );
	for ( index = 0; index < ( unsigned ) ( width * height * 4 ); index++ ) {
		pixels[index] = ( index * 2654435761u + seed * 40503u ) >> 13;
		if ( opaque && index % 4 == 3 ) {
			pixels[index] = 255;
		}
	}
	return pixels;
}

int RunTextureStep( int count, char **field ) {
	byte gamma[256];
	char text[600];
	image_t *image;
	byte *pixels;
	int index;

	if ( !strcmp( field[0], "glconfig" ) ) {
		glConfig.isFullscreen = atoi( field[1] );
		glConfig.colorBits = atoi( field[2] );
		glConfig.maxTextureSize = atoi( field[3] );
		glConfig.deviceSupportsGamma = atoi( field[4] );
		glConfig.textureCompression = TC_NONE;
		glConfig.hardwareType = GLHW_GENERIC;
	} else if ( !strcmp( field[0], "initimages" ) ) {
		/* R_Init's order (tr_init.c): the fog table, then the images. */
		PrepareTextures();
		tr.numImages = 0;
		R_InitFogTable();
		R_InitImages();
		for ( index = 0; index < 256; index++ ) {
			gamma[index] = index;
		}
		R_GammaCorrect( gamma, 256 );
		for ( index = 0; index < 256; index++ ) {
			Com_sprintf( text + index * 2, 3, "%02x", gamma[index] );
		}
		WriteFormatted( "light", "%d %d %08x", tr.overbrightBits, tr.identityLightByte, Bits( tr.identityLight ) );
		WriteRow( "gamma", text );
		for ( index = 0; index < tr.numImages; index++ ) {
			WriteImage( tr.images[index] );
		}
	} else if ( !strcmp( field[0], "pattern" ) ) {
		pixels = Pattern( atoi( field[2] ), atoi( field[3] ), atoi( field[4] ), !strcmp( field[5], "opaque" ) );
		image = R_CreateImage( field[1], pixels, atoi( field[2] ), atoi( field[3] ), atoi( field[6] ), atoi( field[7] ),
			WrapMode( field[8] ) );
		free( pixels );
		WriteImage( image );
	} else if ( !strcmp( field[0], "find" ) ) {
		image = Id_FindImageFile( field[1], atoi( field[2] ), atoi( field[3] ), WrapMode( field[4] ) );
		if ( image ) {
			WriteImage( image );
		} else {
			WriteRow( "image", "none" );
		}
	} else if ( !strcmp( field[0], "texturemode" ) ) {
		GL_TextureMode( field[1] );
	} else {
		return 0;
	}
	return 1;
}
