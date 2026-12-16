/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: models and fonts. It includes id's files to reach their static functions.
*/
#include "assets.h"
#include "renderer/tr_model.c"
#undef LL
#include "renderer/tr_surface.c"
#include "renderer/tr_font.c"

int usesIdShaders;

/* Stands in for tr_shader.c's: the names are all the model and skin captures need. The views of the world find
   models' and skins' shaders with id's own (assets_meshes.c). */
shader_t *R_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage ) {
	shader_t *shader;

	if ( usesIdShaders ) {
		return Id_FindShader( name, lightmapIndex, mipRawImage );
	}
	shader = calloc( 1, sizeof( *shader ) );

	Q_strncpyz( shader->name, name, sizeof( shader->name ) );
	return shader;
}

qhandle_t RE_RegisterShaderNoMip( const char *name ) { return 0; }

static void WriteSurface( md3Surface_t *surface ) {
	md3Shader_t *material = (md3Shader_t *)( (byte *)surface + surface->ofsShaders );
	static trRefEntity_t entity;
	int index;

	WriteFormatted( "surface", "%s %d %d %08x %08x %08x", surface->name, surface->numVerts, surface->numTriangles,
		Com_BlockChecksum( (byte *)surface + surface->ofsTriangles, surface->numTriangles * 12 ),
		Com_BlockChecksum( (byte *)surface + surface->ofsSt, surface->numVerts * 8 ),
		Com_BlockChecksum( (byte *)surface + surface->ofsXyzNormals, surface->numFrames * surface->numVerts * 8 ) );
	for ( index = 0; index < surface->numShaders; index++ ) {
		WriteRow( "material", material[index].name );
	}
	/* The first frame as the renderer unpacks it. */
	backEnd.currentEntity = &entity;
	tess.numVertexes = 0;
	LerpMeshVertexes( surface, 0 );
	for ( index = 0; index < surface->numVerts; index++ ) {
		/* Three floats each, without the fourth that pads id's arrays. */
		memmove( &tess.xyz[0][index * 3], tess.xyz[index], 12 );
		memmove( &tess.normal[0][index * 3], tess.normal[index], 12 );
	}
	WriteFormatted( "frame0", "%08x %08x", Com_BlockChecksum( tess.xyz, surface->numVerts * 12 ),
		Com_BlockChecksum( tess.normal, surface->numVerts * 12 ) );
}

/* A checksum of records with a name in each, without what the file has after the name's end. */
static unsigned NamedChecksum( const void *records, int count, int size, int nameOffset, int nameSize ) {
	byte *copy = malloc( count * size + 1 );
	unsigned checksum;
	int index;

	memcpy( copy, records, count * size );
	for ( index = 0; index < count; index++ ) {
		char *name = (char *)copy + index * size + nameOffset;
		int length = strnlen( name, nameSize );

		memset( name + length, 0, nameSize - length );
	}
	checksum = Com_BlockChecksum( copy, count * size );
	free( copy );
	return checksum;
}

static void WriteModel( md3Header_t *model ) {
	md3Surface_t *surface = (md3Surface_t *)( (byte *)model + model->ofsSurfaces );
	int index;

	WriteFormatted( "model", "%d %d %d %08x %08x", model->numFrames, model->numTags, model->numSurfaces,
		NamedChecksum( (byte *)model + model->ofsFrames, model->numFrames, sizeof( md3Frame_t ), 40, 16 ),
		NamedChecksum( (byte *)model + model->ofsTags, model->numFrames * model->numTags, sizeof( md3Tag_t ), 0,
			MAX_QPATH ) );
	for ( index = 0; index < model->numSurfaces; index++ ) {
		WriteSurface( surface );
		surface = (md3Surface_t *)( (byte *)surface + surface->ofsEnd );
	}
}

static void WriteFont( const fontInfo_t *font ) {
	int index;

	for ( index = 0; index < GLYPHS_PER_FONT; index++ ) {
		const glyphInfo_t *glyph = &font->glyphs[index];

		WriteFormatted( "glyph", "%d %d %d %d %d %d %d %08x %08x %08x %08x %s", glyph->height, glyph->top,
			glyph->bottom, glyph->pitch, glyph->xSkip, glyph->imageWidth, glyph->imageHeight, Bits( glyph->s ),
			Bits( glyph->t ), Bits( glyph->s2 ), Bits( glyph->t2 ), glyph->shaderName );
	}
	WriteFormatted( "font", "%08x %s", Bits( font->glyphScale ), font->name );
}

int RunModelStep( int count, char **field ) {
	static model_t *model;
	static fontInfo_t font;
	md3Tag_t *tag;
	int index;

	if ( !strcmp( field[0], "model" ) ) {
		index = RE_RegisterModel( field[1] );
		model = index ? tr.models[index] : NULL;
		if ( !model ) {
			WriteRow( "levels", "none" );
			return 1;
		}
		WriteFormatted( "levels", "%d", model->numLods );
		for ( index = 0; index < model->numLods; index++ ) {
			WriteModel( model->md3[index] );
		}
		/* The table of models is small; the next one takes the same place. */
		tr.numModels = 1;
	} else if ( !strcmp( field[0], "tag" ) ) {
		tag = R_GetTag( model->md3[0], atoi( field[2] ), field[1] );
		if ( tag ) {
			WriteFormatted( "tag", "%08x %08x %08x %08x", Bits( tag->origin[0] ), Bits( tag->origin[1] ),
				Bits( tag->origin[2] ), Bits( tag->axis[0][0] ) );
		} else {
			WriteRow( "tag", "none" );
		}
	} else if ( !strcmp( field[0], "font" ) ) {
		memset( &font, 0, sizeof( font ) );
		RE_RegisterFont( "", atoi( field[1] ), &font );
		WriteFont( &font );
	} else {
		return 0;
	}
	return 1;
}
