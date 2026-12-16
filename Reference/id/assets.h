/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what the asset captures share. Only the third capture program links them.
*/
#ifndef SQ3_ID_ASSETS_H
#define SQ3_ID_ASSETS_H

#include "capture.h"
#include "renderer/tr_local.h"

/* A row of formatted text. */
void QDECL WriteFormatted( const char *label, const char *format, ... );

/* The bits of a float, so that a trace compares it exactly. */
unsigned Bits( float value );

int RunMaterialStep( int count, char **field );
int RunImageStep( int count, char **field );
int RunModelStep( int count, char **field );
int RunSoundStep( int count, char **field );
int RunTextureStep( int count, char **field );
int RunShaderStep( int count, char **field );
int RunDeformStep( int count, char **field );
int RunSkyStep( int count, char **field );
int RunFogStep( int count, char **field );
int RunPortalStep( int count, char **field );
int RunFlareStep( int count, char **field );
int RunStageStep( int count, char **field );
int RunRenderWorldStep( int count, char **field );
int RunViewStep( int count, char **field );
int RunRoQStep( int count, char **field );

/* id's R_FindImageFile, which assets_materials.c replaces for the material captures. */
image_t *Id_FindImageFile( const char *name, qboolean mipmap, qboolean allowPicmip, int glWrapClampMode );

/* Sets up the cvars tr_image.c reads, once. */
void PrepareTextures( void );

/* Whether the texture stand-ins for OpenGL write what they are given (assets_textures.c). */
extern int recordsTextures;

/* Whether R_FindImageFile is id's own rather than the material steps' stand-in (assets_materials.c). */
extern int usesIdImages;

/* Sets up the functions id's renderer calls the engine through, once. */
void PrepareRenderer( void );

/* R_LoadImage, and the pixels are thrown away. */
qboolean ImageLoads( const char *name );

/* id's R_FindShader, which assets_materials.c names so that the material captures can stand in for it. */
shader_t *Id_FindShader( const char *name, int lightmapIndex, qboolean mipRawImage );

/* Whether model and skin loading finds shaders with id's R_FindShader rather than by name only (assets_models.c). */
extern int usesIdShaders;

/* Sets up the cvars and skins tr_mesh.c needs, for the views of the world (assets_meshes.c). */
void PrepareMeshes( void );

/* Runs a mesh model step (assets_meshes.c); returns 0 for a verb it doesn't know. */
int RunMeshStep( int count, char **field );

/* The name of the film a script started last. */
extern char filmName[MAX_QPATH];
#endif
