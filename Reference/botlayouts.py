#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the byte offsets of the structures the game module and the bot library pass each other.

The game module is bytecode built by lcc for a 32-bit machine, so a structure in its memory has the layout a C
compiler gives it on 32-bit x86: four-byte pointers, four-byte alignment. This script compiles id's own headers for
i386 to assembly, never running anything, and reads each `offsetof` and `sizeof` back from the constants. The result
is `Engine/Tests/Quake3ServerTests/Fixtures/bot-layouts.txt`, which `BotMemoryLayoutTests` checks the server's
`BotMemoryLayout` against.

Usage: python3 Reference/botlayouts.py [--check]
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIXTURE = HERE.parent / 'Engine/Tests/Quake3ServerTests/Fixtures/bot-layouts.txt'

# Each structure and the fields whose offsets are pinned, in id's order.
STRUCTURES = [
    ('bot_input_t', ['thinktime', 'dir', 'speed', 'viewangles', 'actionflags', 'weapon']),
    ('usercmd_t', ['serverTime', 'angles', 'buttons', 'weapon', 'forwardmove', 'rightmove', 'upmove']),
    ('bot_entitystate_t', ['type', 'flags', 'origin', 'angles', 'old_origin', 'mins', 'maxs', 'groundent', 'solid', 'modelindex', 'modelindex2', 'frame', 'event', 'eventParm', 'powerups', 'weapon', 'legsAnim', 'torsoAnim']),
    ('aas_entityinfo_t', ['valid', 'type', 'flags', 'ltime', 'update_time', 'number', 'origin', 'angles', 'old_origin', 'lastvisorigin', 'mins', 'maxs', 'groundent', 'solid', 'modelindex', 'modelindex2', 'frame', 'event', 'eventParm', 'powerups', 'weapon', 'legsAnim', 'torsoAnim']),
    ('aas_areainfo_t', ['contents', 'flags', 'presencetype', 'cluster', 'mins', 'maxs', 'center']),
    ('aas_trace_t', ['startsolid', 'fraction', 'endpos', 'ent', 'lastarea', 'area', 'planenum']),
    ('aas_clientmove_t', ['endpos', 'endarea', 'velocity', 'trace', 'presencetype', 'stopevent', 'endcontents', 'time', 'frames']),
    ('aas_altroutegoal_t', ['origin', 'areanum', 'starttraveltime', 'goaltraveltime', 'extratraveltime']),
    ('aas_predictroute_t', ['endpos', 'endarea', 'stopevent', 'endcontents', 'endtravelflags', 'numareas', 'time']),
    ('bot_goal_t', ['origin', 'areanum', 'mins', 'maxs', 'entitynum', 'number', 'flags', 'iteminfo']),
    ('bot_initmove_t', ['origin', 'velocity', 'viewoffset', 'entitynum', 'client', 'thinktime', 'presencetype', 'viewangles', 'or_moveflags']),
    ('bot_moveresult_t', ['failure', 'type', 'blocked', 'blockentity', 'traveltype', 'flags', 'weapon', 'movedir', 'ideal_viewangles']),
    ('projectileinfo_t', ['name', 'model', 'flags', 'gravity', 'damage', 'radius', 'visdamage', 'damagetype', 'healthinc', 'push', 'detonation', 'bounce', 'bouncefric', 'bouncestop']),
    ('weaponinfo_t', ['valid', 'number', 'name', 'model', 'level', 'weaponindex', 'flags', 'projectile', 'numprojectiles', 'hspread', 'vspread', 'speed', 'acceleration', 'recoil', 'offset', 'angleoffset', 'extrazvelocity', 'ammoamount', 'ammoindex', 'activate', 'reload', 'spinup', 'spindown', 'proj']),
    ('bot_matchvariable_t', ['offset', 'length']),
    ('bot_match_t', ['string', 'type', 'subtype', 'variables']),
    ('bot_consolemessage_t', ['handle', 'time', 'type', 'message', 'prev', 'next']),
    ('pc_token_t', ['type', 'subtype', 'intvalue', 'floatvalue', 'string']),
]

HEADERS = ['game/q_shared.h', 'game/botlib.h', 'game/be_aas.h', 'game/be_ai_goal.h', 'game/be_ai_move.h',
           'game/be_ai_weap.h', 'game/be_ai_chat.h']


def id_source():
    """The id tree: SWIFTQUAKE3_ID_SOURCE, or Quake-III-Arena/code beside the SwiftQuake3 folder."""
    override = os.environ.get('SWIFTQUAKE3_ID_SOURCE')
    return Path(override).resolve() if override else HERE.parents[1] / 'Quake-III-Arena/code'


def program():
    """The C file: one global constant for each size and offset, named after the structure and field."""
    text = ['#include <stddef.h>'] + [f'#include "{header}"' for header in HEADERS]
    for structure, fields in STRUCTURES:
        text.append(f'const int sq3_{structure}__size = sizeof({structure});')
        for field in fields:
            text.append(f'const int sq3_{structure}__{field} = offsetof({structure}, {field});')
    return '\n'.join(text) + '\n'


def layouts(source):
    """Compiles the program for i386 and returns the lines of the fixture."""
    sdk = subprocess.run(['xcrun', '--show-sdk-path'], check=True, capture_output=True, text=True).stdout.strip()
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / 'layouts.c'
        path.write_text(program())
        assembly = subprocess.run(
            ['xcrun', 'clang', '-w', '-S', '-o', '-', '-target', 'i386-apple-macos10.13', '-isysroot', sdk,
             '-DC_ONLY', '-DID_INLINE=inline', f'-I{source}', f'-I{source / "botlib"}', str(path)],
            check=True, capture_output=True, text=True).stdout
    values = dict(re.findall(r'^_sq3_(\w+):\s*\n\s*\.long\s+(-?\d+)', assembly, re.M))
    rows = ['# structure.field offset (structure size): the 32-bit layout of the game module\'s memory']
    for structure, fields in STRUCTURES:
        rows.append(f'{structure} size {values[f"{structure}__size"]}')
        rows += [f'{structure}.{field} {values[f"{structure}__{field}"]}' for field in fields]
    return '\n'.join(rows) + '\n'


def main():
    text = layouts(id_source())
    if '--check' in sys.argv[1:]:
        if FIXTURE.read_text() != text:
            sys.exit(f'{FIXTURE.name} differs from id\'s headers')
        print(f'{FIXTURE.name}: matches')
    else:
        FIXTURE.write_text(text)
        print(f'wrote {FIXTURE}')


if __name__ == '__main__':
    main()
