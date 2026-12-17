/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the bot library's routing (be_aas_route.c,
be_aas_routealt.c, and the run-time parts of be_aas_reach.c and be_aas_sample.c). Design-doc chunk 14.4, test T14.3.

They run after bots_navigation.c's `aasload`, which loads a map below BotLibLoadMap.

    routeframe <time>          AAS_StartFrame as the library runs it: the first after a load makes the routing
    routetables                the counts of the routing tables and a CRC-32 of each
    routes <seed> <count>      AAS_AreaRouteToGoalArea from a point or an area to an area, with and without the origin
    predicts <seed> <count>    AAS_PredictRoute with stop events drawn at random
    altroutes <seed> <count>   AAS_AlternativeRouteGoals, at most 8 goals
    hides <seed> <count>       AAS_NearestHideArea
    bestareas <seed> <count>   AAS_BestReachableArea, AAS_PointReachabilityAreaIndex, AAS_AreaTravelTime and the
                               area predicates
    randomgoals <seed> <count> AAS_RandomGoalArea, whose rand is the library's (botrandom)
    reachwalk <seed> <count>   AAS_NextAreaReachability, AAS_ReachabilityFromNum, AAS_NextModelReachability
    jumppads <seed> <count>    AAS_BestReachableFromJumpPadArea
    enableareas <seed> <count> AAS_EnableRoutingArea, closing and opening areas at random
    routestats                 the caches held and the floods run so far

Draws come from id's Q_rand, as bots_navigation.c's do; the Swift test draws the same (AASDraws.swift and
AASReplay+Routes.swift). Keep the order of the draws the same in both. Floats are written as their bits in hexadecimal.
*/
#include "capture.h"
#include "bots.h"
#include "botlib/l_libvar.h"
#include "botlib/aasfile.h"
#include "game/be_aas.h"
#include "botlib/be_aas_def.h"

extern aas_t aasworld;
extern int numareacacheupdates, numportalcacheupdates;

/* Functions of the files under test that their headers keep to the AAS's own files (AASINTERN). */
int AAS_StartFrame( float time );
int AAS_AreaRouteToGoalArea( int areanum, vec3_t origin, int goalareanum, int travelflags, int *traveltime,
	int *reachnum );
int AAS_AreaTravelTimeToGoalArea( int areanum, vec3_t origin, int goalareanum, int travelflags );
int AAS_PredictRoute( struct aas_predictroute_s *route, int areanum, vec3_t origin, int goalareanum, int travelflags,
	int maxareas, int maxtime, int stopevent, int stopcontents, int stoptfl, int stopareanum );
int AAS_AlternativeRouteGoals( vec3_t start, int startareanum, vec3_t goal, int goalareanum, int travelflags,
	aas_altroutegoal_t *altroutegoals, int maxaltroutegoals, int type );
int AAS_NearestHideArea( int srcnum, vec3_t origin, int areanum, int enemynum, vec3_t enemyorigin, int enemyareanum,
	int travelflags );
int AAS_BestReachableArea( vec3_t origin, vec3_t mins, vec3_t maxs, vec3_t goalorigin );
int AAS_BestReachableFromJumpPadArea( vec3_t origin, vec3_t mins, vec3_t maxs );
int AAS_PointReachabilityAreaIndex( vec3_t origin );
unsigned short int AAS_AreaTravelTime( int areanum, vec3_t start, vec3_t end );
int AAS_RandomGoalArea( int areanum, int travelflags, int *goalareanum, vec3_t goalorigin );
int AAS_NextAreaReachability( int areanum, int reachnum );
void AAS_ReachabilityFromNum( int num, struct aas_reachability_s *reach );
int AAS_NextModelReachability( int num, int modelnum );
int AAS_EnableRoutingArea( int areanum, int enable );
int AAS_AreaReachability( int areanum );
int AAS_AreaCrouch( int areanum );
int AAS_AreaSwim( int areanum );
int AAS_AreaGrounded( int areanum );
int AAS_AreaLadder( int areanum );
int AAS_AreaJumpPad( int areanum );
int AAS_AreaDoNotEnter( int areanum );
float AAS_AreaVolume( int areanum );
float AAS_AreaGroundFaceArea( int areanum );
int AAS_TravelFlagForType( int traveltype );
int AAS_AreaContentsTravelFlags( int areanum );

/* The travel flags a query draws from: the default most often. */
/* TFL_DEFAULT has no parentheses in be_aas.h, so it gets its own here. */
static const int routeFlags[8] = {
	TFL_DEFAULT, TFL_DEFAULT, TFL_DEFAULT, TFL_DEFAULT, TFL_DEFAULT | TFL_ROCKETJUMP | TFL_BFGJUMP | TFL_GRAPPLEHOOK,
	TFL_WALK | TFL_CROUCH | TFL_AIR, ( TFL_DEFAULT ) & ~TFL_JUMPPAD, TFL_DEFAULT | TFL_LAVA | TFL_SLIME | TFL_DONOTENTER
};

static int seed;

static int Choice( int count ) { return ( ( Q_rand( &seed ) >> 16 ) & 0xffff ) % count; }

static void Bits( const float *values, int count ) { WriteFloatBits( values, count ); }

/* The box around every area but the dummy, 64 units larger each way (bots_navigation.c's WorldBox). */
static void RandomPoint( vec3_t point ) {
	vec3_t mins, maxs;
	int index, axis;

	VectorClear( mins );
	VectorClear( maxs );
	for ( index = 1; index < aasworld.numareas; index++ ) {
		if ( index == 1 ) {
			VectorCopy( aasworld.areas[index].mins, mins );
			VectorCopy( aasworld.areas[index].maxs, maxs );
		}
		AddPointToBounds( aasworld.areas[index].mins, mins, maxs );
		AddPointToBounds( aasworld.areas[index].maxs, mins, maxs );
	}
	for ( axis = 0; axis < 3; axis++ ) {
		mins[axis] -= 64;
		maxs[axis] += 64;
		point[axis] = mins[axis] + Q_random( &seed ) * ( maxs[axis] - mins[axis] );
	}
}

/* Draws points until one is in an area, 32 times at most, and gives the last. */
static void OpenPoint( vec3_t point ) {
	int tries = 0;

	do {
		RandomPoint( point );
	} while ( !AAS_PointAreaNum( point ) && ++tries < 32 );
}

/* An area other than the dummy. */
static int RandomArea( void ) { return 1 + Choice( aasworld.numareas - 1 ); }

/* A start for a route: a point drawn until it is in an area, or an area's centre. */
static int RandomStart( vec3_t origin ) {
	int area;

	if ( Choice( 2 ) ) {
		OpenPoint( origin );
		area = AAS_PointAreaNum( origin );
		return area ? area : RandomArea();
	}
	area = RandomArea();
	VectorCopy( aasworld.areas[area].center, origin );
	return area;
}

static unsigned crcTable[256];

static unsigned Crc( unsigned crc, const void *data, int length ) {
	const unsigned char *byte = data;
	int index, bit;

	if ( !crcTable[1] ) {
		for ( index = 0; index < 256; index++ ) {
			unsigned value = index;
			for ( bit = 0; bit < 8; bit++ ) {
				value = value & 1 ? 0xedb88320u ^ ( value >> 1 ) : value >> 1;
			}
			crcTable[index] = value;
		}
	}
	while ( length-- ) {
		crc = crcTable[( crc ^ *byte++ ) & 0xff] ^ ( crc >> 8 );
	}
	return crc;
}

static unsigned CrcInt( unsigned crc, int value ) { return Crc( crc, &value, 4 ); }

/* The tables AAS_InitRouting made, each as a count and the CRC-32 of its numbers as 32-bit words, in id's order. */
static void Tables( void ) {
	aas_reversedlink_t *link;
	unsigned links = ~0u, times = ~0u, portals = ~0u, passes = ~0u, flags = ~0u;
	int area, reach, index, numlinks = 0, numtimes = 0, numpasses = 0;

	for ( area = 0; area < aasworld.numareas; area++ ) {
		for ( link = aasworld.reversedreachability[area].first; link; link = link->next ) {
			links = CrcInt( CrcInt( links, link->linknum ), link->areanum );
			numlinks++;
		}
		flags = CrcInt( flags, AAS_AreaContentsTravelFlags( area ) );
		for ( reach = 0; reach < aasworld.areasettings[area].numreachableareas; reach++ ) {
			for ( index = 0; index < aasworld.reversedreachability[area].numlinks; index++ ) {
				times = CrcInt( times, aasworld.areatraveltimes[area][reach][index] );
				numtimes++;
			}
		}
	}
	for ( index = 0; index < aasworld.numportals; index++ ) {
		portals = CrcInt( portals, aasworld.portalmaxtraveltimes[index] );
	}
	for ( reach = 0; reach < aasworld.reachabilitysize; reach++ ) {
		passes = CrcInt( passes, aasworld.reachabilityareas[reach].numareas );
		for ( index = 0; index < aasworld.reachabilityareas[reach].numareas; index++ ) {
			passes = CrcInt( passes, aasworld.reachabilityareaindex[aasworld.reachabilityareas[reach].firstarea + index] );
			numpasses++;
		}
	}
	for ( index = 0; index < 32; index++ ) {
		flags = CrcInt( flags, AAS_TravelFlagForType( index ) );
	}
	FlushPrints();
	fprintf( trace, "routetables\t%d\t%08x\t%d\t%08x\t%d\t%08x\t%d\t%08x\t%08x\n", numlinks, ~links, numtimes, ~times,
		aasworld.numportals, ~portals, numpasses, ~passes, ~flags );
}

/* Routes from a point or an area to an area: with the origin, then without it. */
static void Routes( int count ) {
	vec3_t origin;
	int index, start, goal, flags, found, time, reach;

	for ( index = 0; index < count; index++ ) {
		start = RandomStart( origin );
		goal = RandomArea();
		flags = routeFlags[Choice( 8 )];
		time = reach = -1;
		found = AAS_AreaRouteToGoalArea( start, origin, goal, flags, &time, &reach );
		FlushPrints();
		fprintf( trace, "route\t%d\t%d\t%x\t", start, goal, flags );
		Bits( origin, 3 );
		fprintf( trace, "\t%d", found );
		if ( found ) {
			fprintf( trace, "\t%d\t%d\t%d", time, reach,
				reach > 0 && reach < aasworld.reachabilitysize ? aasworld.reachability[reach].areanum : 0 );
		}
		fprintf( trace, "\t%d\n", AAS_AreaTravelTimeToGoalArea( start, NULL, goal, flags ) );
	}
}

static void Predicts( int count ) {
	static const int contents[4] = { AREACONTENTS_LAVA | AREACONTENTS_SLIME, AREACONTENTS_WATER,
		AREACONTENTS_JUMPPAD | AREACONTENTS_TELEPORTER, AREACONTENTS_CLUSTERPORTAL };
	static const int stopflags[4] = { TFL_JUMP, TFL_WATER | TFL_SLIME, TFL_TELEPORT | TFL_JUMPPAD, TFL_ELEVATOR };
	aas_predictroute_t route;
	vec3_t origin;
	int index, start, goal, flags, events, found, maxareas, maxtime, stopcontents, stoptfl, stoparea;

	for ( index = 0; index < count; index++ ) {
		start = RandomStart( origin );
		goal = RandomArea();
		flags = routeFlags[Choice( 8 )];
		events = Choice( 16 ) & ~RSE_NOROUTE;
		maxareas = Choice( 3 ) ? 0 : 1 + Choice( 20 );
		maxtime = Choice( 3 ) ? 0 : 50 + Choice( 2000 );
		stopcontents = contents[Choice( 4 )];
		stoptfl = stopflags[Choice( 4 )];
		stoparea = RandomArea();
		memset( &route, 0, sizeof( route ) );
		found = AAS_PredictRoute( &route, start, origin, goal, flags, maxareas, maxtime, events, stopcontents, stoptfl,
			stoparea );
		FlushPrints();
		fprintf( trace, "predict\t%d\t%d\t%x\t%x\t%d\t%d\t%x\t%x\t%d\t%d\t", start, goal, flags, events, maxareas,
			maxtime, stopcontents, stoptfl, stoparea, found );
		Bits( route.endpos, 3 );
		fprintf( trace, "\t%d\t%x\t%x\t%x\t%d\t%d\n", route.endarea, route.stopevent, route.endcontents,
			route.endtravelflags, route.numareas, route.time );
	}
}

static void AlternativeRoutes( int count ) {
	aas_altroutegoal_t goals[8];
	vec3_t origin, goalorigin;
	int index, start, goal, flags, type, found, number;

	for ( index = 0; index < count; index++ ) {
		start = RandomStart( origin );
		goal = RandomArea();
		VectorCopy( aasworld.areas[goal].center, goalorigin );
		flags = routeFlags[Choice( 8 )];
		type = 1 + Choice( 7 );
		found = AAS_AlternativeRouteGoals( origin, start, goalorigin, goal, flags, goals, 8, type );
		FlushPrints();
		fprintf( trace, "altroute\t%d\t%d\t%x\t%d\t%d", start, goal, flags, type, found );
		for ( number = 0; number < found; number++ ) {
			fprintf( trace, "\t%d %d %d %d ", goals[number].areanum, goals[number].starttraveltime,
				goals[number].goaltraveltime, goals[number].extratraveltime );
			Bits( goals[number].origin, 3 );
		}
		fputc( '\n', trace );
	}
}

static void Hides( int count ) {
	vec3_t origin, enemy;
	int index, area, enemyarea, flags;

	for ( index = 0; index < count; index++ ) {
		area = RandomStart( origin );
		enemyarea = RandomStart( enemy );
		flags = routeFlags[Choice( 8 )];
		FlushPrints();
		fprintf( trace, "hide\t%d\t%d\t%x\t%d\n", area, enemyarea, flags,
			AAS_NearestHideArea( 0, origin, area, 0, enemy, enemyarea, flags ) );
	}
}

static void BestAreas( int count ) {
	vec3_t origin, mins, maxs, goal, other;
	int index, area, axis;

	for ( index = 0; index < count; index++ ) {
		RandomPoint( origin );
		for ( axis = 0; axis < 3; axis++ ) {
			mins[axis] = -Choice( 33 );
			maxs[axis] = Choice( 33 );
		}
		VectorClear( goal );
		area = AAS_BestReachableArea( origin, mins, maxs, goal );
		FlushPrints();
		fputs( "bestarea\t", trace );
		Bits( origin, 3 );
		fprintf( trace, "\t%d\t", area );
		Bits( goal, 3 );
		fprintf( trace, "\t%d", AAS_PointReachabilityAreaIndex( origin ) );
		area = RandomArea();
		OpenPoint( other );
		fprintf( trace, "\t%d\t%d\t%d%d%d%d%d%d\t%d\t", area, AAS_AreaTravelTime( area, origin, other ),
			AAS_AreaCrouch( area ) != 0, AAS_AreaSwim( area ) != 0, AAS_AreaGrounded( area ) != 0,
			AAS_AreaLadder( area ) != 0, AAS_AreaJumpPad( area ) != 0, AAS_AreaDoNotEnter( area ) != 0,
			AAS_AreaReachability( area ) );
		{
			float measures[2];
			measures[0] = AAS_AreaVolume( area );
			measures[1] = AAS_AreaGroundFaceArea( area );
			Bits( measures, 2 );
		}
		fputc( '\n', trace );
	}
	FlushPrints();
	fprintf( trace, "reachindex\t%d\n", AAS_PointReachabilityAreaIndex( NULL ) );
}

static void RandomGoals( int count ) {
	vec3_t origin;
	int index, area, flags, goal, found;

	for ( index = 0; index < count; index++ ) {
		area = RandomArea();
		flags = routeFlags[Choice( 8 )];
		goal = 0;
		VectorClear( origin );
		found = AAS_RandomGoalArea( area, flags, &goal, origin );
		FlushPrints();
		fprintf( trace, "randomgoal\t%d\t%x\t%d\t%d\t", area, flags, found, goal );
		Bits( origin, 3 );
		fputc( '\n', trace );
	}
}

static void ReachabilityWalk( int count ) {
	aas_reachability_t reach;
	int index, area, number, model, steps, walked[300];

	for ( index = 0; index < count; index++ ) {
		area = Choice( 4 ) ? RandomArea() : Choice( 2 ) ? 0 : aasworld.numareas;
		number = 0;
		steps = 0;
		do {
			number = AAS_NextAreaReachability( area, number );
			walked[steps++] = number;
		} while ( number && steps < 300 );
		AAS_ReachabilityFromNum( Choice( aasworld.reachabilitysize + 2 ) - 1, &reach );
		FlushPrints();
		fprintf( trace, "reachwalk\t%d", area );
		for ( number = 0; number < steps; number++ ) {
			fprintf( trace, "\t%d", walked[number] );
		}
		fprintf( trace, "\t%d %d %d %x %d ", reach.areanum, reach.facenum, reach.edgenum, reach.traveltype,
			reach.traveltime );
		Bits( reach.start, 3 );
		fputc( ' ', trace );
		Bits( reach.end, 3 );
		fputc( '\n', trace );
	}
	for ( model = 0; model < 64; model++ ) {
		fprintf( trace, "models\t%d", model );
		number = 0;
		do {
			number = AAS_NextModelReachability( number, model );
			fprintf( trace, "\t%d", number );
		} while ( number );
		fputc( '\n', trace );
	}
}

static void JumpPads( int count ) {
	vec3_t origin, mins, maxs;
	int index, axis, area;

	for ( index = 0; index < count; index++ ) {
		RandomPoint( origin );
		for ( axis = 0; axis < 3; axis++ ) {
			mins[axis] = -8 - Choice( 64 );
			maxs[axis] = 8 + Choice( 64 );
		}
		area = AAS_BestReachableFromJumpPadArea( origin, mins, maxs );
		FlushPrints();
		fputs( "jumppad\t", trace );
		Bits( origin, 3 );
		fprintf( trace, "\t%d\n", area );
	}
}

static void EnableAreas( int count ) {
	int index, area, enable, result;

	for ( index = 0; index < count; index++ ) {
		area = Choice( 8 ) ? RandomArea() : Choice( 2 ) ? 0 : aasworld.numareas;
		enable = Choice( 3 ) - 1;
		result = AAS_EnableRoutingArea( area, enable );
		FlushPrints();
		fprintf( trace, "enable\t%d\t%d\t%d\n", area, enable, result );
	}
}

/* The caches held and the floods run: how many of each kind, and how many travel times they hold. */
static void Statistics( void ) {
	aas_routingcache_t *cache;
	int areacaches = 0, portalcaches = 0, times = 0, held;

	for ( cache = aasworld.oldestcache; cache; cache = cache->time_next ) {
		held = ( cache->size - (int)sizeof( aas_routingcache_t ) ) / 3;
		if ( cache->type == CACHETYPE_AREA ) {
			areacaches++;
		} else {
			portalcaches++;
		}
		times += held;
	}
	FlushPrints();
	fprintf( trace, "routestats\t%d\t%d\t%d\t%d\t%d\t%d\n", numareacacheupdates, numportalcacheupdates,
		aasworld.frameroutingupdates, areacaches, portalcaches, times );
}

/* The verbs that draw: each takes a seed and a count. */
static const struct {
	const char *verb;
	void ( *run )( int count );
} drawingVerbs[] = {
	{ "routes", Routes }, { "predicts", Predicts }, { "altroutes", AlternativeRoutes }, { "hides", Hides },
	{ "bestareas", BestAreas }, { "randomgoals", RandomGoals }, { "reachwalk", ReachabilityWalk },
	{ "jumppads", JumpPads }, { "enableareas", EnableAreas },
};

int RunBotRoutingStep( int count, char **field ) {
	char text[32];
	int index;

	if ( !strcmp( field[0], "routeframe" ) ) {
		Com_sprintf( text, sizeof( text ), "%d", AAS_StartFrame( (float)atof( field[1] ) ) );
		WriteRow( "routeframe", text );
		Com_sprintf( text, sizeof( text ), "%d", aasworld.initialized );
		WriteRow( "initialized", text );
		return 1;
	}
	if ( !strcmp( field[0], "routetables" ) ) {
		Tables();
		return 1;
	}
	if ( !strcmp( field[0], "routestats" ) ) {
		Statistics();
		return 1;
	}
	for ( index = 0; index < (int)( sizeof( drawingVerbs ) / sizeof( drawingVerbs[0] ) ); index++ ) {
		if ( !strcmp( field[0], drawingVerbs[index].verb ) ) {
			seed = atoi( field[1] );
			drawingVerbs[index].run( atoi( field[2] ) );
			return 1;
		}
	}
	return 0;
}
