/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the renderer of the client capture, which draws nothing and writes every call id's
client and its modules make of it, one line to a call, to the call trace (client.c). The port's RecordingRenderer
answers by the same rules, so that both write the same lines:

- Models, skins and shaders each have their own handles, from 1 in the order of first registration, and start again
  at every BeginRegistration, as id's renderer does (R_Init). A name asked again gets its handle again.
- A model is found as RE_RegisterModel finds one: the file and its two lower levels of detail, each with the MD3
  identifier. One that isn't keeps its handle and answers 0. Bounds and tags come from the file itself (level 0), as
  R_ModelBounds and R_LerpTag give them. LoadWorld registers the map's inline models, "*0" on, as R_LoadSubmodels does.
- A skin is RE_RegisterSkin's: 0 for an empty name, a missing file or one with no surfaces; any other name than a
  `.skin` file is a skin of one shader.
- A shader is never missing: id's renderer would answer 0 only for a name with no script and no image. Names are
  compared as R_FindShader compares them, case aside and without an extension.
- inPVS asks the collision map's clusters, which are the renderer's; a point outside every cluster is out of sight. MarkFragments finds no fragments until the port
  has tr_marks.c (11.6, deferred-test ledger L-4).
*/
#include "capture.h"
#include "renderer/tr_public.h"

#define MAX_NAMES 4096

void WriteCall( const char *format, ... );
void WriteCallWords( const void *data, int size );
void EndCall( void );

typedef struct {
	char name[MAX_QPATH];
	int found;
	md3Header_t *header;		/* level 0, or NULL */
	vec3_t bounds[2];			/* an inline model's */
	int inline_;
} recordedModel_t;

static recordedModel_t models[MAX_NAMES];
static int modelCount;
static char skins[MAX_NAMES][MAX_QPATH];
static int skinFound[MAX_NAMES];
static int skinCount;
static char shaders[MAX_NAMES][MAX_QPATH];
static int shaderCount;
static char *entityText;
static char *entityCursor;
static int worldLoaded;

static void Reset( void ) {
	int index;

	for ( index = 0; index < modelCount; index++ ) {
		free( models[index].header );
	}
	memset( models, 0, sizeof( models ) );
	modelCount = skinCount = shaderCount = 0;
	free( entityText );
	entityText = entityCursor = NULL;
	worldLoaded = 0;
}

static void RecordShutdown( qboolean destroyWindow ) {
	WriteCall( "shutdown\t%d", destroyWindow );
	EndCall();
}

static void RecordBeginRegistration( glconfig_t *config ) {
	Reset();
	memset( config, 0, sizeof( *config ) );
	Q_strncpyz( config->renderer_string, "SwiftQuake3 recording renderer", sizeof( config->renderer_string ) );
	config->maxTextureSize = 2048;
	config->maxActiveTextures = 2;
	config->colorBits = 32;
	config->depthBits = 24;
	config->stencilBits = 8;
	config->vidWidth = 640;
	config->vidHeight = 480;
	config->windowAspect = 640.0f / 480.0f;
	config->displayFrequency = 60;
	config->isFullscreen = qtrue;
	WriteCall( "beginregistration" );
	EndCall();
}

/* Reads a whole file as the renderer does, or NULL. */
static void *ReadWhole( const char *path, int *size ) {
	void *buffer, *copy;
	int length = FS_ReadFile( path, &buffer );

	if ( !buffer ) {
		return NULL;
	}
	copy = malloc( length );
	memcpy( copy, buffer, length );
	FS_FreeFile( buffer );
	if ( size ) {
		*size = length;
	}
	return copy;
}

static qhandle_t RecordRegisterModel( const char *name ) {
	int index, level, found = 0;
	char path[1024], suffix[16];
	unsigned *file;
	recordedModel_t *model;

	WriteCall( "registermodel\t%s", name );
	if ( !name[0] || strlen( name ) >= MAX_QPATH ) {
		WriteCall( "\t0" );
		EndCall();
		return 0;
	}
	for ( index = 0; index < modelCount; index++ ) {
		if ( !strcmp( models[index].name, name ) ) {
			WriteCall( "\t%d", models[index].found ? index + 1 : 0 );
			EndCall();
			return models[index].found ? index + 1 : 0;
		}
	}
	model = &models[modelCount++];
	Q_strncpyz( model->name, name, sizeof( model->name ) );
	for ( level = 2; level >= 0; level-- ) {
		strcpy( path, name );
		if ( level ) {
			if ( strrchr( path, '.' ) ) {
				*strrchr( path, '.' ) = 0;
			}
			sprintf( suffix, "_%d.md3", level );
			strcat( path, suffix );
		}
		file = ReadWhole( path, NULL );
		if ( !file ) {
			continue;
		}
		if ( LittleLong( file[0] ) != MD3_IDENT ) {
			free( file );
			found = 0;
			break;
		}
		found = 1;
		if ( level == 0 ) {
			model->header = (md3Header_t *)file;
		} else {
			free( file );
		}
	}
	model->found = found;
	WriteCall( "\t%d", found ? modelCount : 0 );
	EndCall();
	return found ? modelCount : 0;
}

/* CommaParse (tr_image.c), which is static there. */
static char *SkinParse( char **data_p ) {
	int c = 0, len;
	char *data;
	static	char	com_token[MAX_TOKEN_CHARS];

	data = *data_p;
	len = 0;
	com_token[0] = 0;

	// make sure incoming data is valid
	if ( !data ) {
		*data_p = NULL;
		return com_token;
	}

	while ( 1 ) {
		// skip whitespace
		while( (c = *data) <= ' ') {
			if( !c ) {
				break;
			}
			data++;
		}


		c = *data;

		// skip double slash comments
		if ( c == '/' && data[1] == '/' )
		{
			while (*data && *data != '\n')
				data++;
		}
		// skip /* */ comments
		else if ( c=='/' && data[1] == '*' ) 
		{
			while ( *data && ( *data != '*' || data[1] != '/' ) ) 
			{
				data++;
			}
			if ( *data ) 
			{
				data += 2;
			}
		}
		else
		{
			break;
		}
	}

	if ( c == 0 ) {
		return "";
	}

	// handle quoted strings
	if (c == '\"')
	{
		data++;
		while (1)
		{
			c = *data++;
			if (c=='\"' || !c)
			{
				com_token[len] = 0;
				*data_p = ( char * ) data;
				return com_token;
			}
			if (len < MAX_TOKEN_CHARS)
			{
				com_token[len] = c;
				len++;
			}
		}
	}

	// parse a regular word
	do
	{
		if (len < MAX_TOKEN_CHARS)
		{
			com_token[len] = c;
			len++;
		}
		data++;
		c = *data;
	} while (c>32 && c != ',' );

	if (len == MAX_TOKEN_CHARS)
	{
//		Com_Printf ("Token exceeded %i chars, discarded.\n", MAX_TOKEN_CHARS);
		len = 0;
	}
	com_token[len] = 0;

	*data_p = ( char * ) data;
	return com_token;
}

static qhandle_t RecordRegisterSkin( const char *name ) {
	int index, length, surfaces = 0;
	char *text, *cursor, *token;

	WriteCall( "registerskin\t%s", name );
	if ( !name[0] || strlen( name ) >= MAX_QPATH ) {
		WriteCall( "\t0" );
		EndCall();
		return 0;
	}
	for ( index = 0; index < skinCount; index++ ) {
		if ( !Q_stricmp( skins[index], name ) ) {
			WriteCall( "\t%d", skinFound[index] ? index + 1 : 0 );
			EndCall();
			return skinFound[index] ? index + 1 : 0;
		}
	}
	index = skinCount++;
	Q_strncpyz( skins[index], name, MAX_QPATH );
	length = strlen( name );
	if ( length < 5 || strcmp( name + length - 5, ".skin" ) ) {
		skinFound[index] = 1;
	} else if ( ( text = ReadWhole( name, &length ) ) ) {
		/* Counted as RE_RegisterSkin parses (CommaParse), tags left out. */
		text = realloc( text, length + 1 );
		text[length] = 0;
		cursor = text;
		while ( cursor && *cursor ) {
			token = SkinParse( &cursor );
			if ( !token[0] ) {
				break;
			}
			if ( *cursor == ',' ) {
				cursor++;
			}
			if ( strstr( token, "tag_" ) ) {
				continue;
			}
			SkinParse( &cursor );
			surfaces++;
		}
		free( text );
		skinFound[index] = surfaces > 0;
	}
	WriteCall( "\t%d", skinFound[index] ? index + 1 : 0 );
	EndCall();
	return skinFound[index] ? index + 1 : 0;
}

static qhandle_t RegisterShaderNamed( const char *label, const char *name ) {
	char stripped[MAX_QPATH];
	int index;

	WriteCall( "%s\t%s", label, name );
	if ( !name[0] || strlen( name ) >= MAX_QPATH ) {
		WriteCall( "\t0" );
		EndCall();
		return 0;
	}
	COM_StripExtension( name, stripped );
	for ( index = 0; index < shaderCount; index++ ) {
		if ( !Q_stricmp( shaders[index], stripped ) ) {
			break;
		}
	}
	if ( index == shaderCount ) {
		Q_strncpyz( shaders[shaderCount++], stripped, MAX_QPATH );
	}
	WriteCall( "\t%d", index + 1 );
	EndCall();
	return index + 1;
}

static qhandle_t RecordRegisterShader( const char *name ) { return RegisterShaderNamed( "registershader", name ); }

static qhandle_t RecordRegisterShaderNoMip( const char *name ) {
	return RegisterShaderNamed( "registershadernomip", name );
}

static void RecordLoadWorld( const char *name ) {
	byte *file;
	dheader_t *header;
	dmodel_t *inlineModels;
	int count, index, size;
	recordedModel_t *model;

	WriteCall( "loadworld\t%s", name );
	EndCall();
	if ( worldLoaded ) {
		Com_Error( ERR_DROP, "ERROR: attempted to redundantly load world map\n" );
	}
	worldLoaded = 1;
	file = ReadWhole( name, &size );
	if ( !file ) {
		Com_Error( ERR_DROP, "RE_LoadWorldMap: %s not found", name );
	}
	header = (dheader_t *)file;
	inlineModels = (dmodel_t *)( file + LittleLong( header->lumps[LUMP_MODELS].fileofs ) );
	count = LittleLong( header->lumps[LUMP_MODELS].filelen ) / sizeof( dmodel_t );
	for ( index = 0; index < count; index++ ) {
		model = &models[modelCount++];
		Com_sprintf( model->name, sizeof( model->name ), "*%d", index );
		model->found = model->inline_ = 1;
		memcpy( model->bounds[0], inlineModels[index].mins, sizeof( vec3_t ) );
		memcpy( model->bounds[1], inlineModels[index].maxs, sizeof( vec3_t ) );
	}
	size = LittleLong( header->lumps[LUMP_ENTITIES].filelen );
	entityText = malloc( size + 1 );
	memcpy( entityText, file + LittleLong( header->lumps[LUMP_ENTITIES].fileofs ), size );
	entityText[size] = 0;
	entityCursor = entityText;
	free( file );
}

static void RecordSetWorldVisData( const byte *vis ) {
	WriteCall( "setworldvisdata" );
	EndCall();
}

static void RecordEndRegistration( void ) {
	WriteCall( "endregistration" );
	EndCall();
}

static void RecordClearScene( void ) {
	WriteCall( "clearscene" );
	EndCall();
}

static void RecordAddRefEntityToScene( const refEntity_t *entity ) {
	WriteCall( "addrefentity" );
	WriteCallWords( entity, sizeof( *entity ) );
	EndCall();
}

static void RecordAddPolyToScene( qhandle_t shader, int vertexCount, const polyVert_t *vertices, int count ) {
	WriteCall( "addpoly\t%d\t%d\t%d", shader, vertexCount, count );
	WriteCallWords( vertices, sizeof( *vertices ) * vertexCount * count );
	EndCall();
}

static int RecordLightForPoint( vec3_t point, vec3_t ambient, vec3_t directed, vec3_t direction ) {
	WriteCall( "lightforpoint" );
	WriteCallWords( point, sizeof( vec3_t ) );
	EndCall();
	VectorClear( ambient );
	VectorClear( directed );
	VectorClear( direction );
	return qfalse;
}

static void RecordAddLight( const char *label, const vec3_t origin, float intensity, float r, float g, float b ) {
	float values[4] = { intensity, r, g, b };

	WriteCall( "%s", label );
	WriteCallWords( origin, sizeof( vec3_t ) );
	WriteCallWords( values, sizeof( values ) );
	EndCall();
}

static void RecordAddLightToScene( const vec3_t origin, float intensity, float r, float g, float b ) {
	RecordAddLight( "addlight", origin, intensity, r, g, b );
}

static void RecordAddAdditiveLightToScene( const vec3_t origin, float intensity, float r, float g, float b ) {
	RecordAddLight( "addadditivelight", origin, intensity, r, g, b );
}

static void RecordRenderScene( const refdef_t *view ) {
	WriteCall( "renderscene" );
	WriteCallWords( view, sizeof( *view ) );
	EndCall();
}

static void RecordSetColor( const float *colour ) {
	if ( colour ) {
		WriteCall( "setcolor" );
		WriteCallWords( colour, 4 * sizeof( float ) );
	} else {
		WriteCall( "setcolor\tnone" );
	}
	EndCall();
}

static void RecordDrawStretchPic( float x, float y, float w, float h, float s1, float t1, float s2, float t2,
	qhandle_t shader ) {
	float values[8] = { x, y, w, h, s1, t1, s2, t2 };

	WriteCall( "drawstretchpic" );
	WriteCallWords( values, sizeof( values ) );
	WriteCall( "\t%d", shader );
	EndCall();
}

static void RecordDrawStretchRaw( int x, int y, int w, int h, int columns, int rows, const byte *data, int client,
	qboolean dirty ) {
	WriteCall( "drawstretchraw\t%d\t%d\t%d\t%d\t%d\t%d\t%08x\t%d\t%d", x, y, w, h, columns, rows,
		Checksum( data, columns * rows * 4 ), client, dirty );
	EndCall();
}

static void RecordUploadCinematic( int w, int h, int columns, int rows, const byte *data, int client,
	qboolean dirty ) {
	WriteCall( "uploadcinematic\t%d\t%d\t%d\t%d\t%08x\t%d\t%d", w, h, columns, rows,
		Checksum( data, columns * rows * 4 ), client, dirty );
	EndCall();
}

static void RecordBeginFrame( stereoFrame_t frame ) {
	WriteCall( "beginframe\t%d", frame );
	EndCall();
}

static void RecordEndFrame( int *frontEnd, int *backEnd ) {
	WriteCall( "endframe" );
	EndCall();
	if ( frontEnd ) {
		*frontEnd = 0;
	}
	if ( backEnd ) {
		*backEnd = 0;
	}
}

static int RecordMarkFragments( int pointCount, const vec3_t *points, const vec3_t projection, int maximumPoints,
	vec3_t pointBuffer, int maximumFragments, markFragment_t *fragments ) {
	WriteCall( "markfragments\t%d\t%d\t%d", pointCount, maximumPoints, maximumFragments );
	WriteCallWords( points, pointCount * sizeof( vec3_t ) );
	WriteCallWords( projection, sizeof( vec3_t ) );
	EndCall();
	return 0;
}

static md3Tag_t *TagOf( md3Header_t *header, int frame, const char *name ) {
	md3Tag_t *tag;
	int index;

	if ( frame >= header->numFrames ) {
		frame = header->numFrames - 1;
	}
	tag = (md3Tag_t *)( (byte *)header + header->ofsTags ) + frame * header->numTags;
	for ( index = 0; index < header->numTags; index++, tag++ ) {
		if ( !strcmp( tag->name, name ) ) {
			return tag;
		}
	}
	return NULL;
}

static recordedModel_t *ModelOf( qhandle_t handle ) {
	return handle >= 1 && handle <= modelCount ? &models[handle - 1] : NULL;
}

/* R_LerpTag. */
static int RecordLerpTag( orientation_t *tag, qhandle_t handle, int startFrame, int endFrame, float fraction,
	const char *name ) {
	recordedModel_t *model = ModelOf( handle );
	md3Tag_t *start = NULL, *end = NULL;
	float frontLerp, backLerp;
	int index, found = 0;

	WriteCall( "lerptag\t%d\t%d\t%d\t%08x\t%s", handle, startFrame, endFrame, *(unsigned *)&fraction, name );
	if ( model && model->header ) {
		start = TagOf( model->header, startFrame, name );
		end = TagOf( model->header, endFrame, name );
	}
	if ( !start || !end ) {
		AxisClear( tag->axis );
		VectorClear( tag->origin );
	} else {
		frontLerp = fraction;
		backLerp = 1.0f - fraction;
		for ( index = 0; index < 3; index++ ) {
			tag->origin[index] = start->origin[index] * backLerp + end->origin[index] * frontLerp;
			tag->axis[0][index] = start->axis[0][index] * backLerp + end->axis[0][index] * frontLerp;
			tag->axis[1][index] = start->axis[1][index] * backLerp + end->axis[1][index] * frontLerp;
			tag->axis[2][index] = start->axis[2][index] * backLerp + end->axis[2][index] * frontLerp;
		}
		VectorNormalize( tag->axis[0] );
		VectorNormalize( tag->axis[1] );
		VectorNormalize( tag->axis[2] );
		found = 1;
	}
	WriteCall( "\t%d", found );
	WriteCallWords( tag, sizeof( *tag ) );
	EndCall();
	return found;
}

/* R_ModelBounds. */
static void RecordModelBounds( qhandle_t handle, vec3_t mins, vec3_t maxs ) {
	recordedModel_t *model = ModelOf( handle );
	md3Frame_t *frame;

	if ( model && model->inline_ ) {
		VectorCopy( model->bounds[0], mins );
		VectorCopy( model->bounds[1], maxs );
	} else if ( model && model->header ) {
		frame = (md3Frame_t *)( (byte *)model->header + model->header->ofsFrames );
		VectorCopy( frame->bounds[0], mins );
		VectorCopy( frame->bounds[1], maxs );
	} else {
		VectorClear( mins );
		VectorClear( maxs );
	}
	WriteCall( "modelbounds\t%d", handle );
	WriteCallWords( mins, sizeof( vec3_t ) );
	WriteCallWords( maxs, sizeof( vec3_t ) );
	EndCall();
}

static void RecordRegisterFont( const char *name, int size, fontInfo_t *font ) {
	WriteCall( "registerfont\t%s\t%d", name, size );
	EndCall();
	memset( font, 0, sizeof( *font ) );
}

static void RecordRemapShader( const char *old, const char *new, const char *offset ) {
	WriteCall( "remapshader\t%s\t%s\t%s", old, new, offset );
	EndCall();
}

/* R_GetEntityToken. */
static qboolean RecordGetEntityToken( char *buffer, int size ) {
	const char *token = COM_Parse( &entityCursor );
	qboolean found = qtrue;

	Q_strncpyz( buffer, token, size );
	if ( !entityCursor || !token[0] ) {
		entityCursor = entityText;
		found = qfalse;
	}
	WriteCall( "getentitytoken\t%d\t%s", found, buffer );
	EndCall();
	return found;
}

/* R_inPVS, through the collision map's leaves and clusters. */
static qboolean RecordInPVS( const vec3_t first, const vec3_t second ) {
	byte *visible;
	int cluster;
	qboolean answer;

	visible = CM_ClusterPVS( CM_LeafCluster( CM_PointLeafnum( first ) ) );
	cluster = CM_LeafCluster( CM_PointLeafnum( second ) );
	/* id reads in front of the clusters for a point outside them; here that point is out of sight. */
	answer = cluster >= 0 && ( visible[cluster >> 3] & ( 1 << ( cluster & 7 ) ) ) != 0;
	WriteCall( "inpvs" );
	WriteCallWords( first, sizeof( vec3_t ) );
	WriteCallWords( second, sizeof( vec3_t ) );
	WriteCall( "\t%d", answer );
	EndCall();
	return answer;
}

refexport_t *GetRefAPI( int apiVersion, refimport_t *imports ) {
	static refexport_t exports;

	exports.Shutdown = RecordShutdown;
	exports.BeginRegistration = RecordBeginRegistration;
	exports.RegisterModel = RecordRegisterModel;
	exports.RegisterSkin = RecordRegisterSkin;
	exports.RegisterShader = RecordRegisterShader;
	exports.RegisterShaderNoMip = RecordRegisterShaderNoMip;
	exports.LoadWorld = RecordLoadWorld;
	exports.SetWorldVisData = RecordSetWorldVisData;
	exports.EndRegistration = RecordEndRegistration;
	exports.ClearScene = RecordClearScene;
	exports.AddRefEntityToScene = RecordAddRefEntityToScene;
	exports.AddPolyToScene = RecordAddPolyToScene;
	exports.LightForPoint = RecordLightForPoint;
	exports.AddLightToScene = RecordAddLightToScene;
	exports.AddAdditiveLightToScene = RecordAddAdditiveLightToScene;
	exports.RenderScene = RecordRenderScene;
	exports.SetColor = RecordSetColor;
	exports.DrawStretchPic = RecordDrawStretchPic;
	exports.DrawStretchRaw = RecordDrawStretchRaw;
	exports.UploadCinematic = RecordUploadCinematic;
	exports.BeginFrame = RecordBeginFrame;
	exports.EndFrame = RecordEndFrame;
	exports.MarkFragments = RecordMarkFragments;
	exports.LerpTag = RecordLerpTag;
	exports.ModelBounds = RecordModelBounds;
	exports.RegisterFont = RecordRegisterFont;
	exports.RemapShader = RecordRemapShader;
	exports.GetEntityToken = RecordGetEntityToken;
	exports.inPVS = RecordInPVS;
	return &exports;
}
