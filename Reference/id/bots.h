/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what the bot capture's verb files share (bots.c). Only idcapture-bots links them.
*/
#ifndef SQ3_BOTS_H
#define SQ3_BOTS_H

#include "game/botlib.h"

/* The library's exports, set by the first `botvar` or `botsetup`. */
extern botlib_export_t *botExport;

/* Gives the library its imports (GetBotLibAPI) without setting it up; sets botExport. */
void SetUpBotImports( void );

/* Writes floats as their bits in hexadecimal, separated by spaces. */
void WriteFloatBits( const float *values, int count );

/* One verb of a subject. Returns 0 when the subject does not know the verb. */
int RunBotScriptStep( int count, char **field );
int RunBotNavigationStep( int count, char **field );
int RunBotMovementStep( int count, char **field );
int RunBotAIStep( int count, char **field );
int RunBotWeightStep( int count, char **field );
int RunBotRoutingStep( int count, char **field );
int RunBotChatStep( int count, char **field );
int RunBotReachabilityStep( int count, char **field );
int RunBotGoalStep( int count, char **field );

#endif
