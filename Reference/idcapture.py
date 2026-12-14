#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build id's own 1.32b C files for arm64 with a capture program, and replay the capture scripts.

ioquake3 differs from 1.32b in places Phase 1 must match (Reference/DIFFERENCES.md), and the id source
decides (design doc D-6). These seven files compile for arm64 with the few edits listed in EDITS, so
for them the oracle is id's code itself. id's tree is read, never written to.

Nothing built here is linked into, or copied into, the port.
"""
import ctypes
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ID_FILES = ['qcommon/cmd.c', 'qcommon/cvar.c', 'qcommon/common.c', 'qcommon/md4.c',
            'game/q_math.c', 'game/q_shared.c', 'client/cl_keys.c']
HEADER_FOLDERS = ['qcommon', 'game', 'client', 'renderer', 'cgame', 'ui', 'botlib']
# The only edits made to the copies of id's files, each because arm64 clang would otherwise not do what
# id's shipped builds did (Reference/DIFFERENCES.md, "The id capture program").
EDITS = {
    # `long` was 32 bits on every machine id shipped for; on arm64 it is 64.
    'qcommon/md4.c': [('typedef unsigned long int UINT4;', 'typedef unsigned int UINT4;')],
    'game/q_math.c': [('\tlong i;', '\tint i;'), ('* ( long * ) &y', '* ( int * ) &y')],
    # Key-up commands print `time`, which this function never receives: it is the address of the C
    # library's time(), different in every run. The port passes the event's time, so the copy does too.
    'client/cl_keys.c': [
        ('void CL_AddKeyUpCommands( int key, char *kb ) {', 'void CL_AddKeyUpCommands( int key, char *kb, unsigned time ) {'),
        ('CL_AddKeyUpCommands( key, kb );', 'CL_AddKeyUpCommands( key, kb, time );'),
        ('qboolean\tanykeydown;', 'int\t\t\tanykeydown;'),
    ],
    # A count kept in a qboolean: signed, so clamped at zero, in the Windows build; unsigned for clang.
    'client/keys.h': [('extern\tqboolean\tanykeydown;', 'extern\tint\t\t\tanykeydown;')],
}
# id's C targets little-endian Linux without assembly; char is signed, as on every machine id shipped for.
COMPILE = ['xcrun', 'clang', '-arch', 'arm64', '-std=gnu89', '-w', '-O2', '-ffp-contract=off', '-fsigned-char',
           '-fno-strict-aliasing', '-DC_ONLY', '-D__linux__']


def id_source():
    """The id tree: SWIFTQUAKE3_ID_SOURCE, or Quake-III-Arena/code beside the SwiftQuake3 folder."""
    override = os.environ.get('SWIFTQUAKE3_ID_SOURCE')
    return Path(override).resolve() if override else HERE.parents[1] / 'Quake-III-Arena/code'


def stage_source(source, staged):
    """Copies the files the program needs and makes EDITS in the copies."""
    if not (source / 'qcommon/cmd.c').is_file():
        sys.exit(f'No id source at {source} (set SWIFTQUAKE3_ID_SOURCE).')
    shutil.rmtree(staged, ignore_errors=True)
    for folder in HEADER_FOLDERS:
        (staged / folder).mkdir(parents=True)
        for header in (source / folder).glob('*.h'):
            shutil.copy2(header, staged / folder / header.name)
    for name in ID_FILES + [name for name in EDITS if name.endswith('.h')]:
        text = (source / name).read_bytes()
        for old, new in EDITS.get(name, []):
            if text.count(old.encode()) != 1:
                sys.exit(f'{name}: expected exactly one "{old}"')
            text = text.replace(old.encode(), new.encode())
        (staged / name).write_bytes(text)


def symbols(objects, *flags):
    listing = subprocess.run(['xcrun', 'nm', '-j', *flags, *objects], check=True, capture_output=True, text=True)
    return {line for line in listing.stdout.split() if line.startswith('_')}


def write_stubs(objects, path):
    """Defines every engine function that is called but not linked; calling one stops the capture."""
    system = ctypes.CDLL(None)
    missing = sorted(name[1:] for name in symbols(objects, '-u') - symbols(objects, '-U')
                     if not hasattr(system, name[1:]))
    lines = ['#include <stdio.h>', '#include <stdlib.h>',
             'static void Unexpected( const char *name ) '
             '{ fprintf( stderr, "idcapture: unexpected call of %s\\n", name ); exit( 1 ); }']
    lines += [f'void {name}( void ) {{ Unexpected( "{name}" ); }}' for name in missing]
    path.write_text('\n'.join(lines) + '\n')


def build(destination=HERE / 'build/id'):
    """Builds the capture program and returns its path."""
    staged = destination / 'source'
    stage_source(id_source(), staged)
    objects = []
    for file in [staged / name for name in ID_FILES] + sorted((HERE / 'id').glob('*.c')):
        output = destination / f'{file.stem}-{file.parent.name}.o'
        subprocess.run([*COMPILE, '-I', staged, '-I', HERE / 'id', '-c', file, '-o', output], check=True)
        objects.append(output)
    stubs = destination / 'stubs.c'
    write_stubs(objects, stubs)
    program = destination / 'idcapture'
    subprocess.run([*COMPILE, *objects, stubs, '-o', program], check=True)
    return program


def capture(program, work):
    """Runs every capture and returns {fixture name: captured bytes}."""
    captured = {}
    runs = [('math.txt', ['math'])]
    runs += [(f'{script.stem}.txt', ['script', script]) for script in sorted((HERE / 'id/scripts').glob('*.script'))]
    for name, arguments in runs:
        output = work / name
        result = subprocess.run([program, *arguments, output], capture_output=True, text=True, timeout=60)
        if result.returncode != 0:
            sys.exit(f'idcapture failed on {name}: {result.stderr.strip()} (status {result.returncode})')
        captured[name] = output.read_bytes()
    return captured


if __name__ == '__main__':
    print(build())
