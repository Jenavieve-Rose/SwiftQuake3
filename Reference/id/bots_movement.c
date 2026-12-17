/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the area awareness system's movement prediction
(be_aas_move.c). Design-doc chunk 14.5, test T14.4.

They run on a file `aasload` loaded (bots_navigation.c), which also reads the settings (AAS_InitSettings).

    aassettings                     every setting, as bits
    aaspredict <seed> <count>       AAS_PredictClientMovement from drawn starts, velocities, commands and events
    aashitbox <seed> <count>        AAS_ClientMovementHitBBox against a drawn box near the start
    aasjumps <seed> <count>         for drawn reachabilities: AAS_JumpReachRunStart, AAS_RocketJumpZVelocity,
                                    AAS_BFGJumpZVelocity and AAS_HorizontalVelocityForJump
    aasground <seed> <count>        AAS_DropToFloor, AAS_OnGround, AAS_Swimming, AAS_AgainstLadder, AAS_SetMovedir
    aasphysics <seed> <count>       AAS_Accelerate, AAS_ApplyFriction and AAS_ClipToBBox on drawn numbers

Everything is drawn from id's own Q_rand, one draw after another in statement order; the Swift test draws the same
(AASMovementDraws.swift). Keep the order of the draws the same in both. Floats are written as their bits in
hexadecimal, a vector's three separated by spaces.
*/
#include "capture.h"
#include "bots.h"
#include "botlib/l_libvar.h"
#include "botlib/aasfile.h"
#include "game/be_aas.h"
#include "botlib/be_aas_def.h"

extern aas_t aasworld;
extern aas_settings_t aassettings;

/* Functions of the file under test that no header declares. */
void AAS_Accelerate( vec3_t velocity, float frametime, vec3_t wishdir, float wishspeed, float accel );
void AAS_ApplyFriction( vec3_t vel, float friction, float stopspeed, float frametime );
int AAS_ClipToBBox( aas_trace_t *trace, vec3_t start, vec3_t end, int presencetype, vec3_t mins, vec3_t maxs );

static int seed;

static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static void DrawVector( vec3_t vector, float scale ) {
	vector[0] = Q_crandom( &seed ) * scale;
	vector[1] = Q_crandom( &seed ) * scale;
	vector[2] = Q_crandom( &seed ) * scale;
}

/* A start: a reachability's start or end a unit up, an area's centre, or a point anywhere in the world's box. */
static void Start( vec3_t origin ) {
	int kind = Choice( 4 ), axis;
	vec3_t mins, maxs;

	if ( kind < 2 && aasworld.reachabilitysize > 1 ) {
		aas_reachability_t *reach = &aasworld.reachability[1 + Choice( aasworld.reachabilitysize - 1 )];
		VectorCopy( kind ? reach->end : reach->start, origin );
		origin[2] += 1;
	} else if ( kind == 2 && aasworld.numareas > 1 ) {
		/* VectorCopy is a macro that reads its source three times, so the area is drawn first. */
		axis = 1 + Choice( aasworld.numareas - 1 );
		VectorCopy( aasworld.areas[axis].center, origin );
	} else {
		VectorCopy( aasworld.areas[1].mins, mins );
		VectorCopy( aasworld.areas[1].maxs, maxs );
		for ( axis = 1; axis < aasworld.numareas; axis++ ) {
			AddPointToBounds( aasworld.areas[axis].mins, mins, maxs );
			AddPointToBounds( aasworld.areas[axis].maxs, mins, maxs );
		}
		for ( axis = 0; axis < 3; axis++ ) {
			origin[axis] = mins[axis] + Q_random( &seed ) * ( maxs[axis] - mins[axis] );
		}
	}
}

static void WriteTraceFields( const aas_trace_t *result ) {
	fprintf( trace, "\t%d\t", result->startsolid );
	WriteFloatBits( &result->fraction, 1 );
	fputc( '\t', trace );
	WriteFloatBits( result->endpos, 3 );
	fprintf( trace, "\t%d\t%d\t%d\t%d", result->ent, result->lastarea, result->area, result->planenum );
}

/* One row of a prediction: its result, then every field of aas_clientmove_t in order. */
static void WriteMove( const char *label, int result, const aas_clientmove_t *move ) {
	FlushPrints();
	fprintf( trace, "%s\t%d\t", label, result );
	WriteFloatBits( move->endpos, 3 );
	fprintf( trace, "\t%d\t", move->endarea );
	WriteFloatBits( move->velocity, 3 );
	WriteTraceFields( &move->trace );
	fprintf( trace, "\t%d\t%d\t%d\t", move->presencetype, move->stopevent, move->endcontents );
	WriteFloatBits( &move->time, 1 );
	fprintf( trace, "\t%d\n", move->frames );
}

static void Settings( void ) {
	FlushPrints();
	fputs( "settings\t", trace );
	WriteFloatBits( (const float *)&aassettings, sizeof( aassettings ) / sizeof( float ) );
	fputc( '\n', trace );
}

static void Predict( int count ) {
	static const float frameTimes[4] = { 0.1f, 0.05f, 0.025f, 0 };
	static const int events[7] = { 0,
		SE_HITGROUND | SE_ENTERWATER | SE_ENTERSLIME | SE_ENTERLAVA | SE_HITGROUNDDAMAGE | SE_TOUCHJUMPPAD
			| SE_TOUCHTELEPORTER,
		SE_ENTERWATER | SE_ENTERSLIME | SE_ENTERLAVA | SE_HITGROUNDDAMAGE | SE_GAP, SE_ENTERAREA | SE_HITGROUNDAREA,
		SE_TOUCHJUMPPAD | SE_TOUCHTELEPORTER | SE_TOUCHCLUSTERPORTAL, SE_LEAVEGROUND, SE_HITGROUNDDAMAGE };
	vec3_t origin, velocity, command, other;
	aas_clientmove_t move;
	int index, presence, onGround, kind, commandFrames, maximumFrames, stopEvent, stopArea, entity, visualize;
	float frameTime;

	for ( index = 0; index < count; index++ ) {
		Start( origin );
		DrawVector( velocity, 320 );
		if ( !Choice( 3 ) ) {
			VectorClear( velocity );
		}
		presence = Choice( 4 ) ? PRESENCE_NORMAL : PRESENCE_CROUCH;
		onGround = Choice( 2 );
		DrawVector( command, 400 );
		command[2] = 0;
		kind = Choice( 5 );
		if ( kind == 1 ) {
			command[2] = 224;
		} else if ( kind == 2 ) {
			command[2] = -400;
		} else if ( kind == 3 ) {
			command[2] = Q_crandom( &seed ) * 100;
		} else if ( kind == 4 ) {
			VectorClear( command );
		}
		commandFrames = Choice( 5 );
		maximumFrames = 1 + Choice( 40 );
		frameTime = frameTimes[Choice( 4 )];
		kind = Choice( 8 );
		stopEvent = kind == 7 ? Q_rand( &seed ) & ( 0x1fff & ~SE_HITBOUNDINGBOX ) : events[kind];
		stopArea = 0;
		if ( Choice( 2 ) ) {
			Start( other );
			stopArea = AAS_PointAreaNum( other );
		}
		entity = Choice( 8 ) ? -1 : 0;
		visualize = !Choice( 16 );
		WriteMove( "predict", AAS_PredictClientMovement( &move, entity, origin, presence, onGround, velocity, command,
			commandFrames, maximumFrames, frameTime, stopEvent, stopArea, visualize ), &move );
	}
}

static void HitBox( int count ) {
	vec3_t origin, velocity, command, centre, mins, maxs;
	aas_clientmove_t move;
	int index, axis, onGround, commandFrames, maximumFrames;
	float size;

	for ( index = 0; index < count; index++ ) {
		Start( origin );
		DrawVector( velocity, 320 );
		DrawVector( command, 400 );
		command[2] = Choice( 2 ) ? 224 : 0;
		VectorCopy( origin, centre );
		centre[0] += Q_crandom( &seed ) * 256;
		centre[1] += Q_crandom( &seed ) * 256;
		centre[2] += Q_crandom( &seed ) * 64;
		size = 8 + Q_random( &seed ) * 32;
		for ( axis = 0; axis < 3; axis++ ) {
			mins[axis] = centre[axis] - size;
			maxs[axis] = centre[axis] + size;
		}
		onGround = Choice( 2 );
		commandFrames = 1 + Choice( 10 );
		maximumFrames = 1 + Choice( 20 );
		WriteMove( "hitbox", AAS_ClientMovementHitBBox( &move, -1, origin, PRESENCE_NORMAL, onGround, velocity, command,
			commandFrames, maximumFrames, 0.1f, mins, maxs, qfalse ), &move );
	}
}

static void Jumps( int count ) {
	aas_reachability_t *reach;
	vec3_t runStart, end;
	float rocket, bfg, speed, velocities[3];
	int index, kind, result;

	if ( aasworld.reachabilitysize < 2 ) {
		return;
	}
	for ( index = 0; index < count; index++ ) {
		kind = 1 + Choice( aasworld.reachabilitysize - 1 );
		reach = &aasworld.reachability[kind];
		AAS_JumpReachRunStart( reach, runStart );
		rocket = AAS_RocketJumpZVelocity( reach->start );
		bfg = AAS_BFGJumpZVelocity( reach->start );
		velocities[0] = 0;
		velocities[1] = aassettings.phys_jumpvel;
		velocities[2] = rocket;
		FlushPrints();
		fprintf( trace, "jump\t%d\t", kind );
		WriteFloatBits( runStart, 3 );
		fputc( '\t', trace );
		WriteFloatBits( &rocket, 1 );
		fputc( '\t', trace );
		WriteFloatBits( &bfg, 1 );
		for ( kind = 0; kind < 3; kind++ ) {
			speed = 0;
			result = AAS_HorizontalVelocityForJump( velocities[kind], reach->start, reach->end, &speed );
			fprintf( trace, "\t%d ", result );
			WriteFloatBits( &speed, 1 );
		}
		VectorCopy( reach->end, end );
		end[2] += Q_crandom( &seed ) * 128;
		speed = 0;
		result = AAS_HorizontalVelocityForJump( Q_random( &seed ) * 600, reach->start, end, &speed );
		fprintf( trace, "\t%d ", result );
		WriteFloatBits( &speed, 1 );
		fputc( '\n', trace );
	}
}

static void Ground( int count ) {
	static vec3_t standing[2] = { { -15, -15, -24 }, { 15, 15, 32 } }, item[2] = { { -15, -15, -15 }, { 15, 15, 15 } };
	vec3_t origin, dropped, angles, direction;
	int index, isItem, presence, kind, dropResult, onGround;

	for ( index = 0; index < count; index++ ) {
		Start( origin );
		isItem = Choice( 2 );
		presence = Choice( 2 ) ? PRESENCE_NORMAL : PRESENCE_CROUCH;
		kind = Choice( 4 );
		if ( kind == 0 ) {
			VectorSet( angles, 0, -1, 0 );
		} else if ( kind == 1 ) {
			VectorSet( angles, 0, -2, 0 );
		} else {
			angles[0] = Q_crandom( &seed ) * 90;
			angles[1] = Q_random( &seed ) * 360;
			angles[2] = 0;
		}
		VectorCopy( origin, dropped );
		dropResult = AAS_DropToFloor( dropped, isItem ? item[0] : standing[0], isItem ? item[1] : standing[1] );
		onGround = AAS_OnGround( origin, presence, -1 );
		AAS_SetMovedir( angles, direction );
		FlushPrints();
		fprintf( trace, "ground\t%d\t", dropResult );
		WriteFloatBits( dropped, 3 );
		fprintf( trace, "\t%d\t%d\t%d\t", onGround, AAS_Swimming( origin ), AAS_AgainstLadder( origin ) );
		WriteFloatBits( direction, 3 );
		fputc( '\n', trace );
	}
}

static void Physics( int count ) {
	vec3_t velocity, direction, start, end, centre, mins, maxs;
	aas_trace_t result;
	float speed, acceleration, frameTime, friction, stopSpeed, size;
	int index, axis, presence, hit;

	for ( index = 0; index < count; index++ ) {
		DrawVector( velocity, 400 );
		DrawVector( direction, 1 );
		VectorNormalize( direction );
		speed = Q_random( &seed ) * 400;
		acceleration = Q_random( &seed ) * 12;
		frameTime = 0.01 + Q_random( &seed ) * 0.1;
		AAS_Accelerate( velocity, frameTime, direction, speed, acceleration );
		FlushPrints();
		fputs( "physics\t", trace );
		WriteFloatBits( velocity, 3 );
		friction = Q_random( &seed ) * 8;
		stopSpeed = Q_random( &seed ) * 200;
		AAS_ApplyFriction( velocity, friction, stopSpeed, frameTime );
		fputc( '\t', trace );
		WriteFloatBits( velocity, 3 );
		DrawVector( start, 256 );
		DrawVector( end, 256 );
		DrawVector( centre, 128 );
		size = Q_random( &seed ) * 64;
		for ( axis = 0; axis < 3; axis++ ) {
			mins[axis] = centre[axis] - size;
			maxs[axis] = centre[axis] + size;
		}
		presence = Choice( 2 ) ? PRESENCE_NORMAL : PRESENCE_CROUCH;
		memset( &result, 0, sizeof( result ) );
		hit = AAS_ClipToBBox( &result, start, end, presence, mins, maxs );
		fprintf( trace, "\t%d", hit );
		WriteTraceFields( &result );
		fputc( '\n', trace );
	}
}

int RunBotMovementStep( int count, char **field ) {
	seed = count > 1 ? atoi( field[1] ) : 0;
	if ( !strcmp( field[0], "aassettings" ) ) {
		Settings();
	} else if ( !strcmp( field[0], "aaspredict" ) && count > 2 ) {
		Predict( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aashitbox" ) && count > 2 ) {
		HitBox( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aasjumps" ) && count > 2 ) {
		Jumps( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aasground" ) && count > 2 ) {
		Ground( atoi( field[2] ) );
	} else if ( !strcmp( field[0], "aasphysics" ) && count > 2 ) {
		Physics( atoi( field[2] ) );
	} else {
		return 0;
	}
	return 1;
}
