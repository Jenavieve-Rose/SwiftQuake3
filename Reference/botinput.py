#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the bot AI's view turning and user commands as id's `ai_main.c` computes them in the bytecode.

`AngleDifference`, `BotChangeViewAngle`, `BotChangeViewAngles` and `BotInputToUserCommand` are cut from id's
`game/ai_main.c` and staged with `q_math.c` by qvmfloat.py, so that clang does their arithmetic in single precision
as lcc's bytecode does. A small driver feeds them seeded inputs, with stand-ins for the traps they call, and prints
every input and result as the bits of its floats. The result is
`Engine/Tests/Quake3GameTests/Fixtures/bot-input.tsv`, which `BotInputTests` checks `BotInputConversion` against.

Usage: python3 Reference/botinput.py [--check]
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import qvmfloat

HERE = Path(__file__).resolve().parent
FIXTURE = HERE.parent / 'Engine/Tests/Quake3GameTests/Fixtures/bot-input.tsv'
FUNCTIONS = ['AngleDifference', 'BotChangeViewAngle', 'BotChangeViewAngles', 'BotInputToUserCommand']

# What the cut functions need from the rest of the game: the fields of bot_state_t they read, and the traps.
PRELUDE = '''#include "q_shared.h"
#include "botlib.h"
#include "chars.h"
#include <stdio.h>
#include <stdlib.h>
typedef struct { int integer; } sq3_cvar_t;
typedef struct {
	int client, enemy, character;
	vec3_t viewangles, ideal_viewangles, viewanglespeed;
} bot_state_t;
sq3_cvar_t bot_challenge;
float sq3_factor, sq3_maxchange;
float trap_Characteristic_BFloat(int character, int index, float min, float max) {
	return index == CHARACTERISTIC_VIEW_FACTOR ? sq3_factor : sq3_maxchange;
}
void trap_EA_View(int client, vec3_t viewangles) {}
'''

DRIVER = r'''
static unsigned int sq3_seed = 1234567u;
static unsigned int sq3_next(void) { sq3_seed = sq3_seed * 1664525u + 1013904223u; return sq3_seed >> 8; }
static float sq3_range(float low, float high) { return low + (high - low) * (float)(sq3_next() & 0xffff) / 65535.0f; }
static unsigned int sq3_bits(float value) { unsigned int bits; memcpy(&bits, &value, 4); return bits; }
static void sq3_vector(const vec3_t v) { printf("\t%08x\t%08x\t%08x", sq3_bits(v[0]), sq3_bits(v[1]), sq3_bits(v[2])); }

int main(void) {
	int i, j;
	printf("# kind, inputs, then results; floats as their bits in hex\n");
	for (i = 0; i < 400; i++) {
		float a = sq3_range(-720, 720), b = sq3_range(-720, 720);
		if (i % 7 == 0) b = a + sq3_range(-1, 1);
		printf("difference\t%08x\t%08x\t%08x\n", sq3_bits(a), sq3_bits(b), sq3_bits(AngleDifference(a, b)));
	}
	for (i = 0; i < 400; i++) {
		float angle = sq3_range(-720, 720), ideal = sq3_range(-720, 720), speed = sq3_range(0, 400);
		if (i % 9 == 0) ideal = angle;
		printf("turn\t%08x\t%08x\t%08x\t%08x\n", sq3_bits(angle), sq3_bits(ideal), sq3_bits(speed),
			sq3_bits(BotChangeViewAngle(angle, ideal, speed)));
	}
	for (i = 0; i < 600; i++) {
		bot_state_t bs;
		float thinktime = sq3_range(0, 0.2f);
		memset(&bs, 0, sizeof(bs));
		bot_challenge.integer = i % 3 == 0;
		bs.enemy = i % 4 == 0 ? -1 : 1;
		sq3_factor = sq3_range(0.01f, 1);
		sq3_maxchange = sq3_range(1, 1800);
		for (j = 0; j < 3; j++) {
			bs.viewangles[j] = sq3_range(-360, 360);
			bs.ideal_viewangles[j] = sq3_range(-360, 400);
			bs.viewanglespeed[j] = sq3_range(-300, 300);
		}
		printf("view\t%d\t%d\t%08x\t%08x\t%08x", bot_challenge.integer, bs.enemy >= 0, sq3_bits(sq3_factor),
			sq3_bits(sq3_maxchange), sq3_bits(thinktime));
		sq3_vector(bs.viewangles); sq3_vector(bs.ideal_viewangles); sq3_vector(bs.viewanglespeed);
		BotChangeViewAngles(&bs, thinktime);
		sq3_vector(bs.viewangles); sq3_vector(bs.ideal_viewangles); sq3_vector(bs.viewanglespeed);
		printf("\n");
	}
	for (i = 0; i < 800; i++) {
		bot_input_t bi;
		usercmd_t ucmd;
		int delta[3], time = (int)(sq3_next() & 0xfffff);
		memset(&bi, 0, sizeof(bi));
		bi.actionflags = (int)(sq3_next() & sq3_next() & 0x0fffffff);
		bi.weapon = (int)(sq3_next() % 300);
		bi.speed = i % 5 == 0 ? sq3_range(-500, 900) : sq3_range(0, 400);
		for (j = 0; j < 3; j++) {
			bi.dir[j] = sq3_range(-1, 1);
			bi.viewangles[j] = sq3_range(-720, 720);
			delta[j] = (int)(sq3_next() % 80000) - 40000;
		}
		if (i % 3 == 0) bi.dir[2] = 0;
		if (i % 11 == 0) bi.viewangles[0] = i % 2 ? 90 : -90;
		printf("command\t%d\t%d\t%08x", bi.actionflags, bi.weapon, sq3_bits(bi.speed));
		sq3_vector(bi.dir); sq3_vector(bi.viewangles);
		printf("\t%d\t%d\t%d\t%d", delta[0], delta[1], delta[2], time);
		BotInputToUserCommand(&bi, &ucmd, delta, time);
		printf("\t%d\t%08x\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n", bi.actionflags, sq3_bits(bi.speed),
			ucmd.serverTime, ucmd.angles[0], ucmd.angles[1], ucmd.angles[2], ucmd.buttons, ucmd.weapon,
			ucmd.forwardmove, ucmd.rightmove, ucmd.upmove);
	}
	return 0;
}
'''


def id_source():
    """The id tree: SWIFTQUAKE3_ID_SOURCE, or Quake-III-Arena/code beside the SwiftQuake3 folder."""
    override = os.environ.get('SWIFTQUAKE3_ID_SOURCE')
    return Path(override).resolve() if override else HERE.parents[1] / 'Quake-III-Arena/code'


def cut(text, name):
    """The definition of one function of `ai_main.c`, from its return type to its closing brace."""
    match = re.search(r'^\w[\w \t\*]*\b' + name + r'\s*\([^;{]*\)\s*\{', text, re.M)
    if not match:
        raise SystemExit(f'botinput: ai_main.c has no {name}')
    depth = 0
    for index in range(match.end() - 1, len(text)):
        depth += {'{': 1, '}': -1}.get(text[index], 0)
        if depth == 0:
            return text[match.start():index + 1]
    raise SystemExit(f'botinput: {name} never closes')


def table(source):
    """Builds the staged program, runs it and returns the fixture's text."""
    main = (source / 'game/ai_main.c').read_text(encoding='latin-1')
    functions = '\n\n'.join(cut(main, name) for name in FUNCTIONS)
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        (work / 'sq3_qvm.h').write_text(qvmfloat.HEADER)
        math = (source / 'game/q_math.c').read_text(encoding='latin-1')
        (work / 'q_math.c').write_text(qvmfloat.floats(math, 'game/q_math.c'), encoding='latin-1')
        program = PRELUDE + qvmfloat.floats(functions, 'game/ai_main.c') + DRIVER
        (work / 'botinput.c').write_text(program, encoding='latin-1')
        binary = work / 'botinput'
        subprocess.run(
            ['xcrun', 'clang', '-arch', 'arm64', '-std=gnu89', '-w', '-O2', '-ffp-contract=off', '-fsigned-char',
             '-fno-strict-aliasing', '-DC_ONLY', '-D__linux__', '-include', str(work / 'sq3_qvm.h'),
             f'-I{source / "game"}', f'-I{source / "botlib"}', '-o', str(binary), str(work / 'botinput.c'),
             str(work / 'q_math.c')], check=True)
        return subprocess.run([str(binary)], check=True, capture_output=True, text=True).stdout


def main():
    text = table(id_source())
    if '--check' in sys.argv[1:]:
        if FIXTURE.read_text() != text:
            sys.exit(f'{FIXTURE.name} differs from id\'s ai_main.c')
        print(f'{FIXTURE.name}: matches')
    else:
        FIXTURE.write_text(text)
        print(f'wrote {FIXTURE}')


if __name__ == '__main__':
    main()
