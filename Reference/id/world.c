/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the entities of id's server (sv_world.c, sv_game.c).

As in collision.c, whose draws it shares, a step holds only a seed and a count, and the Swift test draws the same
(WorldReplay.swift). Keep the order of the draws the same in both.
*/
#include "collision.c"
#include "server/server.h"

#define ENTITY_LIMIT 48

/* sv_main.c isn't linked. */
serverStatic_t svs;
server_t sv;
vm_t *gvm;

void SV_SectorList_f( void );
void SV_SetBrushModel( sharedEntity_t *ent, const char *name );

static sharedEntity_t entities[MAX_GENTITIES];

/* world: no entities, on the map that was loaded last. */
static void ClearWorld( void ) {
	memset( &sv, 0, sizeof( sv ) );
	memset( entities, 0, sizeof( entities ) );
	sv.state = SS_GAME;
	sv.gentities = entities;
	sv.gentitySize = sizeof( entities[0] );
	sv.num_entities = MAX_GENTITIES;
	SV_ClearWorld();
}

static void WriteEntity( const sharedEntity_t *entity ) {
	const svEntity_t *place = &sv.svEntities[entity->s.number];
	int index;

	fprintf( trace, "entity\t%d\t%d\t%d\t%x\t", entity->s.number, entity->r.linked, entity->r.linkcount, entity->s.solid );
	Bits( entity->r.absmin, 3 );
	Bits( entity->r.absmax, 3 );
	fprintf( trace, "\t%d\t%d\t%d", place->areanum, place->areanum2, place->lastCluster );
	for ( index = 0; index < place->numClusters; index++ ) {
		fprintf( trace, "\t%d", place->clusternums[index] );
	}
	fputc( '\n', trace );
}

/* Moves an entity somewhere else, with a new shape, or takes it out of the world. */
static void PlaceEntity( void ) {
	static const int contents[4] = { CONTENTS_BODY, CONTENTS_SOLID, CONTENTS_CORPSE, CONTENTS_TRIGGER };
	int number = 1 + Choice( ENTITY_LIMIT ), kind = Choice( 8 ), axis;
	sharedEntity_t *entity = SV_GentityNum( number );
	vec3_t mins, maxs;

	entity->s.number = number;
	if ( kind == 0 ) {
		SV_UnlinkEntity( entity );
		WriteEntity( entity );
		return;
	}
	entity->r.bmodel = qfalse;
	entity->r.svFlags = kind < 3 ? SVF_CAPSULE : 0;
	if ( kind > 5 && CM_NumInlineModels() > 1 ) {
		SV_SetBrushModel( entity, va( "*%i", 1 + Choice( CM_NumInlineModels() - 1 ) ) );
	} else {
		RandomBox( entity->r.mins, entity->r.maxs );
		entity->r.contents = contents[Choice( 4 )];
	}
	CM_ModelBounds( 0, mins, maxs );
	PointIn( mins, maxs, 64, entity->r.currentOrigin );
	VectorClear( entity->r.currentAngles );
	if ( Choice( 2 ) ) {
		for ( axis = 0; axis < 3; axis++ ) {
			entity->r.currentAngles[axis] = Q_crandom( &seed ) * 360;
		}
	}
	/* Clients are told another place, so that a mix-up shows. */
	VectorCopy( entity->r.currentOrigin, entity->s.origin );
	entity->s.origin[2] += 8;
	VectorCopy( entity->r.currentAngles, entity->s.angles );
	entity->s.angles[YAW] += 45;
	entity->r.ownerNum = Choice( 3 ) ? ENTITYNUM_NONE : 1 + Choice( ENTITY_LIMIT );
	SV_LinkEntity( entity );
	WriteEntity( entity );
}

static void ListEntities( int limit ) {
	vec3_t point, mins, maxs, worldMins, worldMaxs;
	int list[MAX_GENTITIES], index, count;

	CM_ModelBounds( 0, worldMins, worldMaxs );
	PointIn( worldMins, worldMaxs, 0, point );
	RandomBox( mins, maxs );
	for ( index = 0; index < 3; index++ ) {
		mins[index] = point[index] + mins[index] * 4;
		maxs[index] = point[index] + maxs[index] * 4;
	}
	count = SV_AreaEntities( mins, maxs, list, limit );
	FlushPrints();
	fprintf( trace, "nearby" );
	for ( index = 0; index < count; index++ ) {
		fprintf( trace, "\t%d", list[index] );
	}
	fputc( '\n', trace );
}

static int RandomPassed( void ) { return Choice( 3 ) ? 1 + Choice( ENTITY_LIMIT ) : ENTITYNUM_NONE; }

/* Half of the traces go towards an entity, since few would meet one by chance. */
static void TraceEntities( int capsule ) {
	vec3_t start, end, mins, maxs;
	trace_t result;
	int mask, passed, target;

	OpenPoint( start );
	RandomEnd( start, end );
	target = Choice( 2 * ENTITY_LIMIT );
	if ( target < ENTITY_LIMIT ) {
		VectorCopy( entities[1 + target].r.currentOrigin, end );
	}
	RandomBox( mins, maxs );
	mask = RandomMask();
	passed = RandomPassed();
	SV_Trace( &result, start, mins, maxs, end, passed, mask, capsule );
	fprintf( trace, "hit\t%d\n", result.entityNum );
	WriteTrace( &result );
	SV_ClipToEntity( &result, start, mins, maxs, end, 1 + target % ENTITY_LIMIT, mask, capsule );
	if ( !( mask & entities[1 + target % ENTITY_LIMIT].r.contents ) ) {
		fprintf( trace, "passes\n" );
		return;
	}
	WriteTrace( &result );
}

/* At a point in an entity's box, or near it. For a capsule id's 1.32b stops the game, and this program's copy of
cm_load.c tests the planes of the last box made (Reference/DIFFERENCES.md): such a point is only marked. */
static void WriteContents( void ) {
	const sharedEntity_t *entity = &entities[1 + Choice( ENTITY_LIMIT )];
	int list[MAX_GENTITIES], count, index, passed;
	vec3_t point;

	PointIn( entity->r.absmin, entity->r.absmax, 4, point );
	passed = RandomPassed();
	count = SV_AreaEntities( point, point, list, MAX_GENTITIES );
	for ( index = 0; index < count; index++ ) {
		if ( list[index] != passed && !entities[list[index]].r.bmodel && entities[list[index]].r.svFlags & SVF_CAPSULE ) {
			fprintf( trace, "capsule\n" );
			return;
		}
	}
	fprintf( trace, "contents\t%x\n", (unsigned)SV_PointContents( point, passed ) );
}

int RunWorldStep( int count, char **field ) {
	int repeat = atoi( field[2] );

	if ( !strcmp( field[0], "world" ) ) {
		ClearWorld();
		return 1;
	}
	if ( !strcmp( field[0], "sectors" ) ) {
		SV_SectorList_f();
		return 1;
	}
	seed = atoi( field[1] );
	if ( !strcmp( field[0], "place" ) ) {
		for ( ; repeat > 0; repeat-- ) {
			PlaceEntity();
		}
	} else if ( !strcmp( field[0], "nearby" ) ) {
		for ( ; repeat > 0; repeat-- ) {
			ListEntities( atoi( field[3] ) );
		}
	} else if ( !strcmp( field[0], "hits" ) ) {
		for ( ; repeat > 0; repeat-- ) {
			TraceEntities( !strcmp( field[3], "capsule" ) );
		}
	} else if ( !strcmp( field[0], "contents" ) ) {
		for ( ; repeat > 0; repeat-- ) {
			WriteContents();
		}
	} else {
		return 0;
	}
	return 1;
}
