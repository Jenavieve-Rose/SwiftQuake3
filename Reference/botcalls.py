#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes every bot-library system call of the game module with the argument words id's engine reads for it.

The numbers come from `gameImport_t` in id's `game/g_public.h`, from `BOTLIB_SETUP = 200` on. The words come from
the call's case in `SV_GameSystemCalls` (`server/sv_game.c`): `i` where it reads `args[n]`, `f` for `VMF(n)` and
`a` for `VMA(n)`, for n from 1 to the highest it reads. The result is
`Engine/Tests/Quake3ServerTests/Fixtures/bot-library-calls.tsv`, which T14.7 (`BotLibraryCallTests`) checks the
server's `BotLibraryCall` against: the same numbers, and the same words for each.

Usage: python3 Reference/botcalls.py [--check]
"""
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIXTURE = HERE.parent / 'Engine/Tests/Quake3ServerTests/Fixtures/bot-library-calls.tsv'
KINDS = {'args[': 'i', 'VMA(': 'a', 'VMF(': 'f'}


def id_source():
    """The id tree: SWIFTQUAKE3_ID_SOURCE, or Quake-III-Arena/code beside the SwiftQuake3 folder."""
    override = os.environ.get('SWIFTQUAKE3_ID_SOURCE')
    return Path(override).resolve() if override else HERE.parents[1] / 'Quake-III-Arena/code'


def calls(source):
    """The fixture's lines: the number, the name and the words of each call."""
    header = (source / 'game/g_public.h').read_text(encoding='latin-1')
    body = header[header.index('BOTLIB_SETUP = 200'):header.index('} gameImport_t;')]
    numbered, number = [], None
    for name, value in re.findall(r'(BOTLIB_\w+)\s*(?:=\s*(\d+))?\s*,?', body):
        number = int(value) if value else number + 1
        numbered.append((number, name))
    calls_c = (source / 'server/sv_game.c').read_text(encoding='latin-1')
    words = {}
    for name, case in re.findall(r'case (BOTLIB_\w+):(.*?)(?=\n\tcase |\n\tdefault)', calls_c, re.S):
        kinds = {}
        for reader, index in re.findall(r'(args\[|VMA\(|VMF\()(\d+)', case):
            if kinds.setdefault(int(index), KINDS[reader]) != KINDS[reader]:
                sys.exit(f'{name} reads argument {index} two ways')
        words[name] = ''.join(kinds.get(n, '?') for n in range(1, max(kinds, default=0) + 1))
    rows = ['# number\tname\targuments (sv_game.c SV_GameSystemCalls: i = args[n], f = VMF(n), a = VMA(n))']
    rows += [f'{number}\t{name}\t{words[name]}' for number, name in numbered]
    return '\n'.join(rows) + '\n'


def main():
    text = calls(id_source())
    if '--check' in sys.argv[1:]:
        if FIXTURE.read_text() != text:
            sys.exit(f'{FIXTURE.name} differs from id\'s source')
        print(f'{FIXTURE.name}: matches')
    else:
        FIXTURE.write_text(text)
        print(f'wrote {FIXTURE}')


if __name__ == '__main__':
    main()
