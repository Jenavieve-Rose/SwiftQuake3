/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the bots' goals, movement and weapons (be_ai_goal.c,
be_ai_move.c, be_ai_weap.c, be_ea.c). Design-doc chunk 14.7, test T14.5.

    goalstate <client>              BotAllocGoalState
    itemweights <goal> <file>       BotLoadItemWeights
    movestate                       BotAllocMoveState
    weaponstate                     BotAllocWeaponState
    weaponweights <weapon> <file>   BotLoadWeaponWeights
    iteminfo                        every item of the item configuration
    levelitems                      every level item in list order, then the map locations and the camp spots
                                    (BotGetNextCampSpotGoal)
    goalentities <first> <seed>     one item entity (ET_ITEM) for each level item that isn't a roam goal, numbered
                                    from `first`, and one more copying a drawn one, each BotLibUpdateEntity'd twice;
                                    then BotUpdateEntityItems and the level items again
    goalchoose <goal> <seed> <count>
                                    for drawn inventories and starts: BotChooseLTGItem, BotChooseNBGItem and
                                    BotTouchingGoal, with the avoid times of every level item after each
    goalavoid <goal> <number> <time>
                                    BotSetAvoidGoalTime, then BotAvoidGoalTime
    goalmove <move> <client> <seed> <runs> <frames> <time>
                                    bots walking between drawn level items (below)
    weaponinfo <weapon>             BotGetWeaponInfo for weapons 0 to 31 (id's check lets 32 through, past the end
                                    of the weapons, so it is left out)
    fightweapon <weapon> <seed> <count>
                                    BotChooseBestFightWeapon for drawn inventories

An inventory is drawn as bots_weights.c draws one. A start is a drawn level item's goal origin, among the items with
a goal area. A goal is BotGetLevelItemGoal(-1, name) for a drawn item's name.

A `goalmove` run draws a start, a goal and a yaw; resets the move state and the bot's input; then for up to
`frames` frames of 0.1 seconds: BotLibStartFrame at the next time, BotInitMoveState with the bot's origin, velocity
and view (entity and client `client`, view offset 26, presence normal, no added flags), BotMoveToGoal with the
default travel flags, EA_GetInput and EA_ResetInput, BotTouchingGoal, BotReachabilityArea and AAS_OnGround
(presence normal), and every fourth frame BotMovementViewTarget (look-ahead 300) and BotPredictVisiblePosition.
The bot then moves by one 0.1 second step of AAS_PredictClientMovement with the input's direction times its speed
as the command, 400 up for a jump, crouching for a crouch, on the ground as AAS_OnGround finds it, and looks at the
ideal view angles when the result has a movement or swim view. A run ends when the bot touches its goal or the
move fails. The bot's own entity is never updated: the library knows only the items' entities.
*/
#include "capture.h"
#include "bots.h"
#include "botlib/l_libvar.h"
#include "botlib/l_script.h"
#include "botlib/l_precomp.h"
#include "botlib/l_struct.h"
#include "botlib/aasfile.h"
#include "botlib/be_aas_bsp.h"
#include "game/be_aas.h"
#include "game/be_ai_goal.h"
#include "game/be_ai_move.h"
#include "game/be_ai_weap.h"

/* be_ai_goal.c's own types, which no header names: the item configuration, level items and map locations. */
typedef struct levelitem_s {
	int number;
	int iteminfo;
	int flags;
	float weight;
	vec3_t origin;
	int goalareanum;
	vec3_t goalorigin;
	int entitynum;
	float timeout;
	struct levelitem_s *prev, *next;
} levelitem_t;

typedef struct iteminfo_s {
	char classname[32];
	char name[MAX_STRINGFIELD];
	char model[MAX_STRINGFIELD];
	int modelindex;
	int type;
	int index;
	float respawntime;
	vec3_t mins;
	vec3_t maxs;
	int number;
} iteminfo_t;

typedef struct itemconfig_s {
	int numiteminfo;
	iteminfo_t *iteminfo;
} itemconfig_t;

typedef struct maplocation_s {
	vec3_t origin;
	int areanum;
	char name[MAX_EPAIRKEY];
	struct maplocation_s *next;
} maplocation_t;

extern itemconfig_t *itemconfig;
extern levelitem_t *levelitems;
extern maplocation_t *maplocations;

int AAS_OnGround( vec3_t origin, int presencetype, int passent );
int AAS_PredictClientMovement( struct aas_clientmove_s *move, int entnum, vec3_t origin, int presencetype,
	int onground, vec3_t velocity, vec3_t cmdmove, int cmdframes, int maxframes, float frametime, int stopevent,
	int stopareanum, int visualize );

#define INVENTORY 256
#define MAX_LISTED 1024

static int seed;

static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static void DrawInventory( int *inventory ) {
	static const int limits[] = { 1, 4, 250, 1000 };
	int index;

	for ( index = 0; index < INVENTORY; index++ ) {
		inventory[index] = Choice( limits[Choice( 4 )] );
	}
}

/* The level items with a goal area, in list order; returns how many. */
static int Starts( levelitem_t **items ) {
	levelitem_t *item;
	int count = 0;

	for ( item = levelitems; item && count < MAX_LISTED; item = item->next ) {
		if ( item->goalareanum ) {
			items[count++] = item;
		}
	}
	return count;
}

static void WriteVector( const vec3_t vector ) {
	fputc( '\t', trace );
	WriteFloatBits( vector, 3 );
}

static void WriteGoal( const char *label, int result, const bot_goal_t *goal ) {
	FlushPrints();
	fprintf( trace, "%s\t%d", label, result );
	WriteVector( goal->origin );
	fprintf( trace, "\t%d", goal->areanum );
	WriteVector( goal->mins );
	WriteVector( goal->maxs );
	fprintf( trace, "\t%d\t%d\t%d\t%d\n", goal->entitynum, goal->number, goal->flags, goal->iteminfo );
}

static void WriteLevelItems( void ) {
	levelitem_t *item;

	FlushPrints();
	for ( item = levelitems; item; item = item->next ) {
		fprintf( trace, "levelitem\t%d\t%d\t%d\t", item->number, item->iteminfo, item->flags );
		WriteFloatBits( &item->weight, 1 );
		WriteVector( item->origin );
		fprintf( trace, "\t%d", item->goalareanum );
		WriteVector( item->goalorigin );
		fprintf( trace, "\t%d\t", item->entitynum );
		WriteFloatBits( &item->timeout, 1 );
		fputc( '\n', trace );
	}
}

static void WriteItemInfo( void ) {
	iteminfo_t *info;
	int index;

	FlushPrints();
	if ( !itemconfig ) {
		fprintf( trace, "iteminfo\tnone\n" );
		return;
	}
	for ( index = 0; index < itemconfig->numiteminfo; index++ ) {
		info = &itemconfig->iteminfo[index];
		fprintf( trace, "iteminfo\t%d\t%s\t%s\t%s\t%d\t%d\t%d\t", info->number, info->classname, info->name,
			info->model, info->modelindex, info->type, info->index );
		WriteFloatBits( &info->respawntime, 1 );
		WriteVector( info->mins );
		WriteVector( info->maxs );
		fputc( '\n', trace );
	}
}

static void WritePlaces( void ) {
	maplocation_t *location;
	bot_goal_t goal;
	int number = 0;

	for ( location = maplocations; location; location = location->next ) {
		FlushPrints();
		fprintf( trace, "maplocation\t%s", location->name );
		WriteVector( location->origin );
		fprintf( trace, "\t%d\n", location->areanum );
	}
	do {
		memset( &goal, 0, sizeof( goal ) );
		number = botExport->ai.BotGetNextCampSpotGoal( number, &goal );
		WriteGoal( "campspot", number, &goal );
	} while ( number );
}

static void UpdateItemEntities( int first ) {
	levelitem_t *items[MAX_LISTED], *item;
	bot_entitystate_t state;
	int count = 0, index, pass, copied;

	for ( item = levelitems; item && count < MAX_LISTED; item = item->next ) {
		if ( !( item->flags & 16 ) ) {
			items[count++] = item;
		}
	}
	copied = count ? Choice( count ) : 0;
	for ( pass = 0; pass < 2; pass++ ) {
		for ( index = 0; index <= count; index++ ) {
			if ( !count ) {
				break;
			}
			item = items[index < count ? index : copied];
			memset( &state, 0, sizeof( state ) );
			state.type = 2;
			state.solid = SOLID_BBOX;
			state.modelindex = itemconfig->iteminfo[item->iteminfo].modelindex;
			VectorCopy( item->origin, state.origin );
			VectorCopy( item->origin, state.old_origin );
			VectorCopy( itemconfig->iteminfo[item->iteminfo].mins, state.mins );
			VectorCopy( itemconfig->iteminfo[item->iteminfo].maxs, state.maxs );
			botExport->BotLibUpdateEntity( first + index, &state );
		}
	}
	botExport->ai.BotUpdateEntityItems();
	WriteLevelItems();
}

static void WriteAvoidTimes( int handle ) {
	levelitem_t *item;
	float time;

	FlushPrints();
	fprintf( trace, "avoid" );
	for ( item = levelitems; item; item = item->next ) {
		time = botExport->ai.BotAvoidGoalTime( handle, item->number );
		fputc( '\t', trace );
		WriteFloatBits( &time, 1 );
	}
	fputc( '\n', trace );
}

static void ChooseGoals( int handle, int count ) {
	static const float maximumTimes[] = { 50, 100, 200, 400 };
	levelitem_t *items[MAX_LISTED], *start;
	int inventory[INVENTORY], draw, starts, chosen, nearby;
	bot_goal_t longTerm, goal;
	vec3_t origin;

	starts = Starts( items );
	for ( draw = 0; draw < count && starts; draw++ ) {
		DrawInventory( inventory );
		start = items[Choice( starts )];
		VectorCopy( start->goalorigin, origin );
		botExport->ai.BotEmptyGoalStack( handle );
		if ( !Choice( 4 ) ) {
			botExport->ai.BotResetAvoidGoals( handle );
		}
		memset( &longTerm, 0, sizeof( longTerm ) );
		chosen = botExport->ai.BotChooseLTGItem( handle, origin, inventory, TFL_DEFAULT );
		botExport->ai.BotGetTopGoal( handle, &longTerm );
		WriteGoal( "ltg", chosen, &longTerm );
		memset( &goal, 0, sizeof( goal ) );
		nearby = botExport->ai.BotChooseNBGItem( handle, origin, inventory, TFL_DEFAULT, chosen ? &longTerm : NULL,
			maximumTimes[Choice( 4 )] );
		botExport->ai.BotGetTopGoal( handle, &goal );
		WriteGoal( "nbg", nearby, &goal );
		FlushPrints();
		fprintf( trace, "touching\t%d\t%d\n", botExport->ai.BotTouchingGoal( origin, &longTerm ),
			botExport->ai.BotTouchingGoal( origin, &goal ) );
		WriteAvoidTimes( handle );
	}
}

static void WriteMove( int frame, const vec3_t origin, const vec3_t velocity, const bot_moveresult_t *result,
	const bot_input_t *input ) {
	FlushPrints();
	fprintf( trace, "move\t%d", frame );
	WriteVector( origin );
	WriteVector( velocity );
	fprintf( trace, "\t%d %d %d %d %d %d %d", result->failure, result->type, result->blocked, result->blockentity,
		result->traveltype, result->flags, result->weapon );
	WriteVector( result->movedir );
	WriteVector( result->ideal_viewangles );
	fputc( '\t', trace );
	WriteFloatBits( &input->thinktime, 1 );
	WriteVector( input->dir );
	fputc( '\t', trace );
	WriteFloatBits( &input->speed, 1 );
	WriteVector( input->viewangles );
	fprintf( trace, "\t%d %d\n", input->actionflags, input->weapon );
}

static void Walk( int handle, int client, int runs, int frames, float time ) {
	levelitem_t *items[MAX_LISTED], *start, *end;
	bot_initmove_t initial;
	bot_moveresult_t result;
	bot_input_t input;
	bot_goal_t goal;
	aas_clientmove_t move;
	vec3_t origin, velocity, view, command, target;
	int run, frame, starts, number, area, touching, presence, found;

	starts = Starts( items );
	for ( run = 0; run < runs && starts; run++ ) {
		/* VectorCopy is a macro that reads its source three times, so a drawn item is held first. */
		start = items[Choice( starts )];
		VectorCopy( start->goalorigin, origin );
		end = items[Choice( starts )];
		memset( &goal, 0, sizeof( goal ) );
		number = botExport->ai.BotGetLevelItemGoal( -1, itemconfig->iteminfo[end->iteminfo].name, &goal );
		VectorSet( view, 0, (float)Choice( 360 ), 0 );
		VectorClear( velocity );
		WriteGoal( "goal", number, &goal );
		if ( number < 0 ) {
			continue;
		}
		botExport->ai.BotResetMoveState( handle );
		botExport->ea.EA_ResetInput( client );
		for ( frame = 0; frame < frames; frame++ ) {
			time += 0.1f;
			botExport->BotLibStartFrame( time );
			memset( &initial, 0, sizeof( initial ) );
			VectorCopy( origin, initial.origin );
			VectorCopy( velocity, initial.velocity );
			VectorSet( initial.viewoffset, 0, 0, 26 );
			initial.entitynum = client;
			initial.client = client;
			initial.thinktime = 0.1f;
			initial.presencetype = PRESENCE_NORMAL;
			VectorCopy( view, initial.viewangles );
			botExport->ai.BotInitMoveState( handle, &initial );
			memset( &result, 0, sizeof( result ) );
			botExport->ai.BotMoveToGoal( &result, handle, &goal, TFL_DEFAULT );
			memset( &input, 0, sizeof( input ) );
			botExport->ea.EA_GetInput( client, 0.1f, &input );
			botExport->ea.EA_ResetInput( client );
			WriteMove( frame, origin, velocity, &result, &input );
			touching = botExport->ai.BotTouchingGoal( origin, &goal );
			area = botExport->ai.BotReachabilityArea( origin, client );
			FlushPrints();
			fprintf( trace, "where\t%d\t%d\t%d\n", touching, area, AAS_OnGround( origin, PRESENCE_NORMAL, client ) );
			if ( frame % 4 == 0 ) {
				VectorClear( target );
				found = botExport->ai.BotMovementViewTarget( handle, &goal, TFL_DEFAULT, 300, target );
				FlushPrints();
				fprintf( trace, "viewtarget\t%d", found );
				WriteVector( target );
				VectorClear( target );
				found = botExport->ai.BotPredictVisiblePosition( origin, area, &goal, TFL_DEFAULT, target );
				fprintf( trace, "\tvisible\t%d", found );
				WriteVector( target );
				fputc( '\n', trace );
			}
			if ( touching || result.failure ) {
				break;
			}
			VectorScale( input.dir, input.speed, command );
			presence = ( input.actionflags & ACTION_CROUCH ) ? PRESENCE_CROUCH : PRESENCE_NORMAL;
			if ( input.actionflags & ACTION_JUMP ) {
				command[2] = 400;
			}
			memset( &move, 0, sizeof( move ) );
			found = AAS_PredictClientMovement( &move, client, origin, presence, AAS_OnGround( origin, presence, client ),
				velocity, command, 1, 1, 0.1f, 0, 0, qfalse );
			if ( found ) {
				VectorCopy( move.endpos, origin );
				VectorCopy( move.velocity, velocity );
			}
			if ( result.flags & ( MOVERESULT_MOVEMENTVIEW | MOVERESULT_SWIMVIEW | MOVERESULT_MOVEMENTVIEWSET ) ) {
				VectorCopy( result.ideal_viewangles, view );
			}
		}
	}
}

static void WriteWeapon( int number, const weaponinfo_t *info ) {
	const projectileinfo_t *projectile = &info->proj;

	FlushPrints();
	fprintf( trace, "weaponinfo\t%d\t%d %d\t%s\t%s\t%d %d %d\t%s\t%d\t", number, info->valid, info->number, info->name,
		info->model, info->level, info->weaponindex, info->flags, info->projectile, info->numprojectiles );
	WriteFloatBits( &info->hspread, 4 );
	WriteVector( info->recoil );
	WriteVector( info->offset );
	WriteVector( info->angleoffset );
	fputc( '\t', trace );
	WriteFloatBits( &info->extrazvelocity, 1 );
	fprintf( trace, "\t%d %d\t", info->ammoamount, info->ammoindex );
	WriteFloatBits( &info->activate, 4 );
	fprintf( trace, "\t%s\t%s\t%d\t", projectile->name, projectile->model, projectile->flags );
	WriteFloatBits( &projectile->gravity, 1 );
	fprintf( trace, "\t%d\t", projectile->damage );
	WriteFloatBits( &projectile->radius, 1 );
	fprintf( trace, "\t%d %d %d\t", projectile->visdamage, projectile->damagetype, projectile->healthinc );
	WriteFloatBits( &projectile->push, 5 );
	fputc( '\n', trace );
}

static void WriteNumber( const char *label, int value ) {
	char text[16];

	Com_sprintf( text, sizeof( text ), "%d", value );
	WriteRow( label, text );
}

int RunBotGoalStep( int count, char **field ) {
	int inventory[INVENTORY], index;
	weaponinfo_t info;
	float time;

	if ( !strcmp( field[0], "goalstate" ) ) {
		WriteNumber( "goalstate", botExport->ai.BotAllocGoalState( atoi( field[1] ) ) );
	} else if ( !strcmp( field[0], "itemweights" ) ) {
		WriteNumber( "itemweights", botExport->ai.BotLoadItemWeights( atoi( field[1] ), field[2] ) );
	} else if ( !strcmp( field[0], "movestate" ) ) {
		WriteNumber( "movestate", botExport->ai.BotAllocMoveState() );
	} else if ( !strcmp( field[0], "weaponstate" ) ) {
		WriteNumber( "weaponstate", botExport->ai.BotAllocWeaponState() );
	} else if ( !strcmp( field[0], "weaponweights" ) ) {
		WriteNumber( "weaponweights", botExport->ai.BotLoadWeaponWeights( atoi( field[1] ), field[2] ) );
	} else if ( !strcmp( field[0], "iteminfo" ) ) {
		WriteItemInfo();
	} else if ( !strcmp( field[0], "levelitems" ) ) {
		WriteLevelItems();
		WritePlaces();
	} else if ( !strcmp( field[0], "goalentities" ) ) {
		seed = atoi( field[2] );
		UpdateItemEntities( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "goalchoose" ) ) {
		seed = atoi( field[2] );
		ChooseGoals( atoi( field[1] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "goalavoid" ) ) {
		botExport->ai.BotSetAvoidGoalTime( atoi( field[1] ), atoi( field[2] ), (float)atof( field[3] ) );
		time = botExport->ai.BotAvoidGoalTime( atoi( field[1] ), atoi( field[2] ) );
		FlushPrints();
		fprintf( trace, "avoidtime\t" );
		WriteFloatBits( &time, 1 );
		fputc( '\n', trace );
	} else if ( !strcmp( field[0], "goalmove" ) ) {
		seed = atoi( field[3] );
		Walk( atoi( field[1] ), atoi( field[2] ), atoi( field[4] ), atoi( field[5] ), (float)atof( field[6] ) );
	} else if ( !strcmp( field[0], "weaponinfo" ) ) {
		for ( index = 0; index < 32; index++ ) {
			memset( &info, 0, sizeof( info ) );
			botExport->ai.BotGetWeaponInfo( atoi( field[1] ), index, &info );
			WriteWeapon( index, &info );
		}
	} else if ( !strcmp( field[0], "fightweapon" ) ) {
		seed = atoi( field[2] );
		for ( index = 0; index < atoi( field[3] ); index++ ) {
			DrawInventory( inventory );
			WriteNumber( "fightweapon", botExport->ai.BotChooseBestFightWeapon( atoi( field[1] ), inventory ) );
		}
	} else {
		return 0;
	}
	return 1;
}
