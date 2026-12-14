/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: images and skins. It includes id's tr_image.c to reach its static functions.
*/
#include "assets.h"

#define R_FindImageFile Id_FindImageFile
#include "renderer/tr_image.c"
#undef R_FindImageFile

qboolean ImageLoads( const char *name ) {
	byte *pixels;
	int width, height;

	R_LoadImage( name, &pixels, &width, &height );
	if ( pixels ) {
		ri.Free( pixels );
	}
	return pixels != NULL;
}

int RunImageStep( int count, char **field ) {
	byte *pixels;
	int width, height, index;
	qhandle_t handle;
	skin_t *skin;

	if ( !strcmp( field[0], "image" ) ) {
		R_LoadImage( field[1], &pixels, &width, &height );
		if ( !pixels ) {
			WriteRow( "image", "none" );
			return 1;
		}
		WriteFormatted( "image", "%d %d %08x", width, height, Com_BlockChecksum( pixels, width * height * 4 ) );
		ri.Free( pixels );
	} else if ( !strcmp( field[0], "skin" ) ) {
		handle = RE_RegisterSkin( field[1] );
		skin = tr.skins[tr.numSkins - 1];
		for ( index = 0; index < skin->numSurfaces; index++ ) {
			WriteFormatted( "surface", "%s|%s", skin->surfaces[index]->name, skin->surfaces[index]->shader->name );
		}
		WriteRow( "skin", handle ? "used" : "default" );
		tr.numSkins = 1;
	} else {
		return 0;
	}
	return 1;
}
