/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the game's shared movement and item rules (bg_pmove.c,
bg_slidemove.c, bg_misc.c), which qvmfloat.py stages to do their arithmetic as the retail bytecode does.

The commands, players, trajectories and items are drawn from id's own Q_rand, so a step holds only a seed and a
count, and the Swift test draws the same (MovementDraws.swift). Keep the order of the draws the same in both. A
structure is written as its 32-bit words in hexadecimal, in the order of its fields.

The world is the map alone: a trace ends on it as SV_Trace's does before it looks at entities (sv_world.c), and
contents are CM_PointContents'. trap_SnapVector rounds to the nearest whole number, as Sys_SnapVector does.
*/
#include "capture.h"
#include "game/bg_public.h"

static int seed;

/* A whole number from 0 to count - 1, from the upper half of the next draw. */
static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static void Words( const void *data, int size ) {
	const unsigned int *word = data;
	int index;

	for ( index = 0; index < size / 4; index++ ) {
		fprintf( trace, "%08x", word[index] );
	}
}

void trap_SnapVector( float *v ) {
	v[0] = rintf( v[0] );
	v[1] = rintf( v[1] );
	v[2] = rintf( v[2] );
}

static void Trace( trace_t *results, const vec3_t start, const vec3_t mins, const vec3_t maxs, const vec3_t end,
	int passEntityNum, int contentMask ) {
	CM_BoxTrace( results, start, end, mins, maxs, 0, contentMask, qfalse );
	results->entityNum = results->fraction != 1.0 ? ENTITYNUM_WORLD : ENTITYNUM_NONE;
}

static int PointContents( const vec3_t point, int passEntityNum ) {
	return CM_PointContents( point, 0 );
}

/* Whether an entity is a place where a player can start: one of the game's spawn points, either team's included. */
static qboolean IsSpawnPoint( const char *classname ) {
	return !strcmp( classname, "info_player_deathmatch" ) || !strcmp( classname, "info_player_start" )
		|| !strcmp( classname, "team_CTF_redspawn" ) || !strcmp( classname, "team_CTF_bluespawn" );
}

/* The origin of the map's wanted spawn point, counted from 0 in the order of the entities and around again past the
last. Returns qfalse when the map has none. */
static qboolean SpawnPoint( int wanted, vec3_t origin ) {
	char *text = CM_EntityString(), *token, key[MAX_TOKEN_CHARS], classname[MAX_TOKEN_CHARS];
	vec3_t at, found[256];
	int count = 0;

	while ( 1 ) {
		token = COM_Parse( &text );
		if ( !text || strcmp( token, "{" ) ) {
			break;
		}
		classname[0] = 0;
		VectorClear( at );
		while ( 1 ) {
			token = COM_Parse( &text );
			if ( !text || !strcmp( token, "}" ) ) {
				break;
			}
			Q_strncpyz( key, token, sizeof( key ) );
			token = COM_Parse( &text );
			if ( !Q_stricmp( key, "classname" ) ) {
				Q_strncpyz( classname, token, sizeof( classname ) );
			} else if ( !Q_stricmp( key, "origin" ) ) {
				sscanf( token, "%f %f %f", &at[0], &at[1], &at[2] );
			}
		}
		if ( IsSpawnPoint( classname ) && count < 256 ) {
			VectorCopy( at, found[count] );
			count++;
		}
	}
	if ( !count ) {
		return qfalse;
	}
	VectorCopy( found[wanted % count], origin );
	return qtrue;
}

/* A player standing at the origin with a few weapons and a medkit, changed as the mode says. */
static void SetUpPlayer( playerState_t *ps, pmove_t *pm, const vec3_t origin, const char *mode ) {
	memset( ps, 0, sizeof( *ps ) );
	memset( pm, 0, sizeof( *pm ) );
	VectorCopy( origin, ps->origin );
	ps->pm_type = PM_NORMAL;
	ps->gravity = DEFAULT_GRAVITY;
	ps->speed = 320;
	ps->groundEntityNum = ENTITYNUM_NONE;
	ps->viewheight = DEFAULT_VIEWHEIGHT;
	ps->stats[STAT_HEALTH] = 100;
	ps->stats[STAT_MAX_HEALTH] = 100;
	ps->stats[STAT_WEAPONS] = ( 1 << WP_GAUNTLET ) | ( 1 << WP_MACHINEGUN ) | ( 1 << WP_SHOTGUN )
		| ( 1 << WP_ROCKET_LAUNCHER ) | ( 1 << WP_LIGHTNING ) | ( 1 << WP_RAILGUN );
	ps->stats[STAT_HOLDABLE_ITEM] = BG_FindItemForHoldable( HI_MEDKIT ) - bg_itemlist;
	ps->ammo[WP_GAUNTLET] = -1;
	ps->ammo[WP_MACHINEGUN] = 30;
	ps->ammo[WP_SHOTGUN] = 4;
	ps->ammo[WP_ROCKET_LAUNCHER] = 2;
	ps->ammo[WP_RAILGUN] = 10;
	ps->weapon = WP_MACHINEGUN;
	pm->tracemask = MASK_PLAYERSOLID;
	pm->pmove_msec = 8;
	if ( !strcmp( mode, "flight" ) ) {
		ps->powerups[PW_FLIGHT] = 1000000;
	} else if ( !strcmp( mode, "haste" ) ) {
		ps->powerups[PW_HASTE] = 1000000;
	} else if ( !strcmp( mode, "invulnerable" ) ) {
		ps->powerups[PW_INVULNERABILITY] = 1000000;
	} else if ( !strcmp( mode, "noclip" ) ) {
		ps->pm_type = PM_NOCLIP;
	} else if ( !strcmp( mode, "spectator" ) ) {
		ps->pm_type = PM_SPECTATOR;
		ps->persistant[PERS_TEAM] = TEAM_SPECTATOR;
		pm->tracemask = MASK_PLAYERSOLID & ~CONTENTS_BODY;
	} else if ( !strcmp( mode, "dead" ) ) {
		ps->pm_type = PM_DEAD;
		ps->stats[STAT_HEALTH] = -10;
		pm->tracemask = MASK_DEADSOLID;
	} else if ( !strcmp( mode, "freeze" ) ) {
		ps->pm_type = PM_FREEZE;
	} else if ( !strcmp( mode, "fixed" ) ) {
		pm->pmove_fixed = 1;
	} else if ( !strcmp( mode, "grapple" ) ) {
		ps->pm_flags |= PMF_GRAPPLE_PULL;
		VectorSet( ps->grapplePoint, origin[0] + 200, origin[1], origin[2] + 100 );
	} else if ( !strcmp( mode, "quiet" ) ) {
		pm->noFootsteps = qtrue;
	}
}

/* The next command: its time, turns, moves, buttons and weapon, each drawn in this order. */
static void DrawCommand( usercmd_t *cmd ) {
	static const signed char moves[7] = { -127, -64, -10, 0, 0, 64, 127 };
	int roll = Choice( 40 ), index;

	if ( roll == 0 ) {
		cmd->serverTime += 300 + Choice( 1500 );
	} else if ( roll == 1 ) {
		cmd->serverTime -= Choice( 20 );
	} else {
		cmd->serverTime += 1 + Choice( 80 );
	}
	for ( index = 0; index < 3; index++ ) {
		if ( Choice( 2 ) ) {
			cmd->angles[index] += Choice( 8193 ) - 4096;
		}
	}
	if ( Choice( 30 ) == 0 ) {
		cmd->angles[PITCH] = Choice( 65536 ) - 32768;
	}
	cmd->forwardmove = Choice( 8 ) ? moves[Choice( 7 )] : (signed char)( Choice( 256 ) - 128 );
	cmd->rightmove = Choice( 8 ) ? moves[Choice( 7 )] : (signed char)( Choice( 256 ) - 128 );
	cmd->upmove = Choice( 8 ) ? moves[Choice( 7 )] : (signed char)( Choice( 256 ) - 128 );
	cmd->buttons = 0;
	if ( Choice( 3 ) == 0 ) {
		cmd->buttons |= BUTTON_ATTACK;
	}
	if ( Choice( 40 ) == 0 ) {
		cmd->buttons |= BUTTON_TALK;
	}
	if ( Choice( 20 ) == 0 ) {
		cmd->buttons |= BUTTON_USE_HOLDABLE;
	}
	if ( Choice( 30 ) == 0 ) {
		cmd->buttons |= BUTTON_GESTURE;
	}
	if ( Choice( 5 ) == 0 ) {
		cmd->buttons |= BUTTON_WALKING;
	}
	if ( Choice( 8 ) == 0 ) {
		cmd->weapon = Choice( 12 );
	}
}

/* `movement seed count start mode`: a player at a spawn point (a number) or a place ("x y z") moving `count` times.
Each command writes the player, what Pmove found, and the player's entity. */
static void Move( char **field ) {
	playerState_t ps;
	pmove_t pm, setup;
	usercmd_t cmd;
	entityState_t es;
	vec3_t origin;
	int remaining = atoi( field[2] ), index;

	seed = atoi( field[1] );
	if ( strchr( field[3], ' ' ) ) {
		sscanf( field[3], "%f %f %f", &origin[0], &origin[1], &origin[2] );
	} else if ( SpawnPoint( atoi( field[3] ), origin ) ) {
		origin[2] += 9;
	} else {
		fprintf( trace, "nospawn\n" );
		return;
	}
	SetUpPlayer( &ps, &setup, origin, field[4] );
	memset( &cmd, 0, sizeof( cmd ) );
	memset( &es, 0, sizeof( es ) );
	cmd.weapon = WP_MACHINEGUN;
	while ( remaining-- > 0 ) {
		DrawCommand( &cmd );
		pm = setup;
		pm.ps = &ps;
		pm.cmd = cmd;
		pm.gauntletHit = Choice( 2 );
		pm.trace = Trace;
		pm.pointcontents = PointContents;
		Pmove( &pm );
		fprintf( trace, "move\t" );
		Words( &ps, sizeof( ps ) );
		fprintf( trace, "\t%d", pm.numtouch );
		for ( index = 0; index < pm.numtouch; index++ ) {
			fprintf( trace, ",%d", pm.touchents[index] );
		}
		fprintf( trace, "\t%d\t%x\t", pm.waterlevel, pm.watertype );
		Words( &pm.xyspeed, 4 );
		fprintf( trace, "\t" );
		Words( pm.mins, 12 );
		Words( pm.maxs, 12 );
		if ( Choice( 4 ) == 0 ) {
			BG_PlayerStateToEntityStateExtraPolate( &ps, &es, cmd.serverTime, Choice( 2 ) );
		} else {
			BG_PlayerStateToEntityState( &ps, &es, Choice( 2 ) );
		}
		fprintf( trace, "\nentity\t" );
		Words( &es, sizeof( es ) );
		fprintf( trace, "\n" );
	}
}

/* A trajectory of any kind, with each number drawn in this order. */
static void DrawTrajectory( trajectory_t *tr ) {
	int axis;

	tr->trType = Choice( 6 );
	tr->trTime = Choice( 10000 );
	tr->trDuration = 1 + Choice( 5000 );
	for ( axis = 0; axis < 3; axis++ ) {
		tr->trBase[axis] = Q_crandom( &seed ) * 2000;
	}
	for ( axis = 0; axis < 3; axis++ ) {
		tr->trDelta[axis] = Q_crandom( &seed ) * 800;
	}
}

/* `trajectories seed count`: where each trajectory is, and how fast it goes, at a time around its start. */
static void Trajectories( char **field ) {
	trajectory_t tr;
	vec3_t place, velocity;
	int remaining = atoi( field[2] ), at;

	seed = atoi( field[1] );
	while ( remaining-- > 0 ) {
		DrawTrajectory( &tr );
		at = tr.trTime + Choice( 8000 ) - 2000;
		BG_EvaluateTrajectory( &tr, at, place );
		BG_EvaluateTrajectoryDelta( &tr, at, velocity );
		fprintf( trace, "trajectory\t" );
		Words( place, 12 );
		Words( velocity, 12 );
		fprintf( trace, "\n" );
	}
}

/* `grabs seed count`: whether a player may take an item in a game type, and whether it is near enough. */
static void Grabs( char **field ) {
	playerState_t ps;
	entityState_t es;
	int remaining = atoi( field[2] ), index, gametype, at;

	seed = atoi( field[1] );
	while ( remaining-- > 0 ) {
		memset( &ps, 0, sizeof( ps ) );
		memset( &es, 0, sizeof( es ) );
		es.modelindex = 1 + Choice( bg_numItems - 1 );
		es.modelindex2 = Choice( 2 );
		gametype = Choice( 8 );
		ps.stats[STAT_HEALTH] = Choice( 300 ) - 50;
		ps.stats[STAT_MAX_HEALTH] = 50 + Choice( 100 );
		ps.stats[STAT_ARMOR] = Choice( 300 );
		ps.stats[STAT_HOLDABLE_ITEM] = Choice( 3 );
		for ( index = 0; index < MAX_WEAPONS; index++ ) {
			ps.ammo[index] = Choice( 250 );
		}
		ps.persistant[PERS_TEAM] = Choice( 4 );
		ps.powerups[PW_REDFLAG] = Choice( 2 );
		ps.powerups[PW_BLUEFLAG] = Choice( 2 );
		ps.powerups[PW_NEUTRALFLAG] = Choice( 2 );
		DrawTrajectory( &es.pos );
		at = es.pos.trTime + Choice( 3000 );
		BG_EvaluateTrajectory( &es.pos, at, ps.origin );
		for ( index = 0; index < 3; index++ ) {
			ps.origin[index] += Choice( 121 ) - 60;
		}
		fprintf( trace, "grab\t%d\t%d\n", BG_CanItemBeGrabbed( gametype, &es, &ps ),
			BG_PlayerTouchesItem( &ps, &es, at ) );
	}
}

/* `jumppads seed count`: a player that touches a jump pad, and the player afterwards. */
static void JumpPads( char **field ) {
	playerState_t ps;
	entityState_t pad;
	int remaining = atoi( field[2] ), axis;

	seed = atoi( field[1] );
	while ( remaining-- > 0 ) {
		memset( &ps, 0, sizeof( ps ) );
		memset( &pad, 0, sizeof( pad ) );
		ps.pm_type = Choice( 4 ) ? PM_NORMAL : PM_NOCLIP;
		ps.powerups[PW_FLIGHT] = Choice( 5 ) == 0;
		ps.jumppad_ent = 100 + Choice( 3 );
		ps.pmove_framecount = Choice( 64 );
		ps.eventSequence = Choice( 10 );
		pad.number = 100 + Choice( 3 );
		for ( axis = 0; axis < 3; axis++ ) {
			pad.origin2[axis] = Choice( 6 ) ? Q_crandom( &seed ) * 900 : 0;
		}
		BG_TouchJumpPad( &ps, &pad );
		fprintf( trace, "pad\t" );
		Words( &ps, sizeof( ps ) );
		fprintf( trace, "\n" );
	}
}

/* `items`: every item of the list, and the one each pickup name finds. */
static void Items( void ) {
	int index, model;

	for ( index = 0; index < bg_numItems; index++ ) {
		const gitem_t *item = &bg_itemlist[index];
		const gitem_t *found = item->pickup_name ? BG_FindItem( item->pickup_name ) : NULL;
		fprintf( trace, "item\t%d\t%d\t%d\t%d\t%d\t", index, item->quantity, item->giType, item->giTag,
			found ? (int)( found - bg_itemlist ) : -1 );
		WriteEscaped( item->classname ? item->classname : "" );
		fprintf( trace, "\t" );
		WriteEscaped( item->pickup_name ? item->pickup_name : "" );
		fprintf( trace, "\t" );
		WriteEscaped( item->pickup_sound ? item->pickup_sound : "" );
		fprintf( trace, "\t" );
		WriteEscaped( item->icon ? item->icon : "" );
		for ( model = 0; model < MAX_ITEM_MODELS; model++ ) {
			fprintf( trace, "\t" );
			WriteEscaped( item->world_model[model] ? item->world_model[model] : "" );
		}
		fprintf( trace, "\t" );
		WriteEscaped( item->precaches ? item->precaches : "" );
		fprintf( trace, "\t" );
		WriteEscaped( item->sounds ? item->sounds : "" );
		fprintf( trace, "\n" );
	}
}

/* `finditem kind number`: the index of the item for a weapon, powerup or holdable item, or -1. */
static void FindItem( char **field ) {
	const gitem_t *item = NULL;
	int number = atoi( field[2] );

	if ( !strcmp( field[1], "weapon" ) ) {
		item = BG_FindItemForWeapon( number );
	} else if ( !strcmp( field[1], "powerup" ) ) {
		item = BG_FindItemForPowerup( number );
	} else if ( !strcmp( field[1], "holdable" ) ) {
		item = BG_FindItemForHoldable( number );
	}
	fprintf( trace, "found\t%d\n", item ? (int)( item - bg_itemlist ) : -1 );
}

int RunMovementStep( int count, char **field ) {
	if ( !strcmp( field[0], "movement" ) ) {
		Move( field );
	} else if ( !strcmp( field[0], "trajectories" ) ) {
		Trajectories( field );
	} else if ( !strcmp( field[0], "grabs" ) ) {
		Grabs( field );
	} else if ( !strcmp( field[0], "jumppads" ) ) {
		JumpPads( field );
	} else if ( !strcmp( field[0], "items" ) ) {
		Items();
	} else if ( !strcmp( field[0], "finditem" ) ) {
		FindItem( field );
	} else {
		return RunLibraryStep( count, field );
	}
	return 1;
}
