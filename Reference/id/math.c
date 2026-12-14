/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: the math trace. Every function of q_math.c that the port keeps runs
over 1,000 inputs drawn from id's own Q_rand, seeded per function, so the Swift test can draw the
same inputs and only the results are stored. Floats are written as their bits in hexadecimal.
*/
#include "capture.h"

#define ROWS 1000

extern vec3_t bytedirs[NUMVERTEXNORMALS];
extern int DirToByte( vec3_t dir );
extern float Q_rsqrt( float number );

static int seed;

static float Coordinate( void ) { return Q_crandom( &seed ) * 4096.0f; }
static float Degrees( void ) { return Q_crandom( &seed ) * 720.0f; }

static void Point( vec3_t out ) {
	out[0] = Coordinate();
	out[1] = Coordinate();
	out[2] = Coordinate();
}

static void Angles( vec3_t out ) {
	out[0] = Degrees();
	out[1] = Degrees();
	out[2] = Degrees();
}

static void Direction( vec3_t out ) {
	Point( out );
	VectorNormalize( out );
}

static void Floats( const float *values, int count ) {
	int index;

	for ( index = 0; index < count; index++ ) {
		fprintf( trace, "%08x", *(const unsigned int *)&values[index] );
	}
}

static void Number( float value ) { Floats( &value, 1 ); }
static void Integer( int value ) { fprintf( trace, "%08x", (unsigned int)value ); }

static void Random( void ) {
	Integer( Q_rand( &seed ) );
	Number( Q_random( &seed ) );
	Number( Q_crandom( &seed ) );
}

static void AngleVectorsRow( void ) {
	vec3_t angles, forward, right, up;

	Angles( angles );
	AngleVectors( angles, forward, right, up );
	Floats( forward, 3 );
	Floats( right, 3 );
	Floats( up, 3 );
}

static void AnglesToAxisRow( void ) {
	vec3_t angles, axis[3];

	Angles( angles );
	AnglesToAxis( angles, axis );
	Floats( axis[0], 9 );
}

static void VectorToAnglesRow( void ) {
	vec3_t vector, angles;

	Point( vector );
	vectoangles( vector, angles );
	Floats( angles, 3 );
}

static void VectorRow( void ) {
	vec3_t first, second, cross;

	Point( first );
	Point( second );
	CrossProduct( first, second, cross );
	Number( DotProduct( first, second ) );
	Floats( cross, 3 );
	Number( Distance( first, second ) );
	Number( VectorNormalize( first ) );
	Floats( first, 3 );
	VectorNormalizeFast( second );
	Floats( second, 3 );
}

static void PerpendicularRow( void ) {
	vec3_t direction, perpendicular, right, up;

	Direction( direction );
	PerpendicularVector( perpendicular, direction );
	MakeNormalVectors( direction, right, up );
	Floats( perpendicular, 3 );
	Floats( right, 3 );
	Floats( up, 3 );
}

static void RotateRow( void ) {
	vec3_t direction, point, rotated, projected;

	Direction( direction );
	Point( point );
	RotatePointAroundVector( rotated, direction, point, Degrees() );
	ProjectPointOnPlane( projected, point, direction );
	Floats( rotated, 3 );
	Floats( projected, 3 );
}

static void PlaneRow( void ) {
	vec3_t a, b, c, mins, maxs;
	vec4_t points;
	cplane_t plane;
	int index;

	Point( a );
	Point( b );
	Point( c );
	PlaneFromPoints( points, a, b, c );
	ClearBounds( mins, maxs );
	AddPointToBounds( a, mins, maxs );
	AddPointToBounds( b, mins, maxs );
	VectorCopy( points, plane.normal );
	plane.dist = points[3];
	plane.type = PlaneTypeForNormal( plane.normal );
	SetPlaneSignbits( &plane );
	Floats( points, 4 );
	Integer( plane.signbits );
	Floats( mins, 3 );
	Floats( maxs, 3 );
	Number( RadiusFromBounds( mins, maxs ) );
	/* The plane through a and b touches their box; a moved one may not. */
	Integer( BoxOnPlaneSide( mins, maxs, &plane ) );
	plane.dist = Coordinate();
	Integer( BoxOnPlaneSide( mins, maxs, &plane ) );
	for ( index = 0; index < 3; index++ ) {
		VectorClear( plane.normal );
		plane.normal[index] = 1;
		plane.type = PlaneTypeForNormal( plane.normal );
		SetPlaneSignbits( &plane );
		Integer( BoxOnPlaneSide( mins, maxs, &plane ) );
	}
}

static void AngleRow( void ) {
	float from = Degrees(), to = Degrees(), fraction = Q_random( &seed );

	Number( LerpAngle( from, to, fraction ) );
	Number( AngleSubtract( from, to ) );
	Number( AngleMod( from ) );
	Number( AngleNormalize360( from ) );
	Number( AngleNormalize180( from ) );
	Number( AngleDelta( from, to ) );
	Integer( ANGLE2SHORT( from ) );
	Number( SHORT2ANGLE( ANGLE2SHORT( from ) ) );
}

static void ByteDirectionRow( void ) {
	vec3_t direction;

	Direction( direction );
	Integer( DirToByte( direction ) );
}

static void ReciprocalRootRow( void ) {
	Number( Q_rsqrt( Q_fabs( Coordinate() ) ) );
}

static const struct { const char *name; void (*row)( void ); } functions[] = {
	{ "random", Random },
	{ "angleVectors", AngleVectorsRow },
	{ "anglesToAxis", AnglesToAxisRow },
	{ "vectorToAngles", VectorToAnglesRow },
	{ "vector", VectorRow },
	{ "perpendicular", PerpendicularRow },
	{ "rotate", RotateRow },
	{ "plane", PlaneRow },
	{ "angle", AngleRow },
	{ "byteDirection", ByteDirectionRow },
	{ "reciprocalRoot", ReciprocalRootRow },
};

void WriteMathTrace( void ) {
	int function, row;

	fprintf( trace, "# byteDirections\n" );
	for ( row = 0; row < NUMVERTEXNORMALS; row++ ) {
		Floats( bytedirs[row], 3 );
		fputc( '\n', trace );
	}
	for ( function = 0; function < (int)( sizeof( functions ) / sizeof( functions[0] ) ); function++ ) {
		seed = function + 1;
		fprintf( trace, "# %s\n", functions[function].name );
		for ( row = 0; row < ROWS; row++ ) {
			functions[function].row();
			fputc( '\n', trace );
		}
	}
}
