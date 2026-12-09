#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build the reference, run its capture commands and check every pinned fixture byte for byte.

    reproduce.py            build, capture into Reference/captures, compare with Reference/Fixtures
    reproduce.py --pin      also write the captures over the fixtures (review the diff before committing)
    reproduce.py --no-build reuse the binaries already in Reference/build

The reference runs in a private folder holding links to the nine id archives only, so loose files
and other archives in the owner's data folder cannot change a trace (risk R8). The retail data is
read, never modified.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import build

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / 'Fixtures'
CAPTURES = HERE / 'captures'
ID_ARCHIVES = [f'pak{number}.pk3' for number in range(9)]
DATA_FOLDER_NAMES = ['Game3', 'Game Files']
INJECTED_ENVIRONMENT = {'SQ3_SEED': '1', 'SQ3_CLOCK_STEP_MSEC': '1'}


def holds_base_game(directory):
    return all((directory / archive).is_file() for archive in ID_ARCHIVES)


def retail_base_game():
    """The owner's baseq3, found the way RetailData.swift finds it."""
    override = os.environ.get('SWIFTQUAKE3_DATA')
    if override:
        return Path(override) if holds_base_game(Path(override)) else None
    for ancestor in HERE.parents:
        for folder_name in DATA_FOLDER_NAMES:
            candidate = ancestor / folder_name / 'baseq3'
            if holds_base_game(candidate):
                return candidate
    return None


def run_reference(server, base_game, work, commands):
    """Runs the dedicated server once, with the injected seed and clock, and returns its log.

    `commands` is a list of console commands, each a list of words, run in order before `quit`.
    """
    base_path, home_path = work / 'base', work / 'home'
    (base_path / 'baseq3').mkdir(parents=True)
    home_path.mkdir()
    for archive in ID_ARCHIVES:
        (base_path / 'baseq3' / archive).symlink_to((base_game / archive).resolve())

    arguments = ['+set', 'fs_basepath', base_path, '+set', 'fs_homepath', home_path, '+set', 'net_enabled', '0']
    for command in commands:
        arguments += ['+' + command[0], *command[1:]]
    result = subprocess.run([server, *arguments, '+quit'], stdin=subprocess.DEVNULL, capture_output=True,
                            text=True, errors='replace', env={**os.environ, **INJECTED_ENVIRONMENT}, timeout=120)
    log = result.stdout + result.stderr
    if result.returncode != 0:
        sys.exit(f'The reference exited with status {result.returncode}:\n{log[-2000:]}')
    if 'is present but its checksum' in log:
        sys.exit('The reference reports that an id archive is not the retail 1.32 file:\n'
                 + '\n'.join(line for line in log.splitlines() if 'WARNING' in line or 'checksum' in line))
    return log


def capture(server, base_game):
    """Runs every capture command and returns {fixture name: captured bytes}."""
    with tempfile.TemporaryDirectory(prefix='sq3-reference-') as work:
        work = Path(work)
        shutil.copy2(HERE / 'inputs/command-lines.txt', work / 'command-lines.txt')
        log = run_reference(server, base_game, work, [
            ['sq3_identity', work / 'reference-identity.tsv'],
            ['sq3_tokens', work / 'command-lines.txt', work / 'command-tokens.tsv'],
        ])
        CAPTURES.mkdir(exist_ok=True)
        (CAPTURES / 'reference.log').write_text(log)
        return {name: (work / name).read_bytes() for name in ('reference-identity.tsv', 'command-tokens.tsv')}


def main(arguments):
    base_game = retail_base_game()
    if base_game is None:
        sys.exit('No retail data: set SWIFTQUAKE3_DATA to a baseq3 folder holding pak0.pk3 … pak8.pk3, '
                 'or keep it in Game3/baseq3 above the project. The reference cannot start without it.')
    binaries = ({name: HERE / 'build/cmake/Release' / name for name in ('ioq3ded', 'ioquake3')}
                if '--no-build' in arguments else build.build())
    for binary in binaries.values():
        print(subprocess.run([binary, '--version'], check=True, capture_output=True, text=True).stdout.strip())

    mismatched = []
    for name, captured in capture(binaries['ioq3ded'], base_game).items():
        (CAPTURES / name).write_bytes(captured)
        if '--pin' in arguments:
            (FIXTURES / name).write_bytes(captured)
        pinned = (FIXTURES / name).read_bytes() if (FIXTURES / name).is_file() else None
        matches = captured == pinned
        print(f'  {"ok      " if matches else "MISMATCH"} {name} ({len(captured.splitlines())} rows)')
        if not matches:
            mismatched.append(name)
    if mismatched:
        sys.exit(f'{len(mismatched)} capture(s) differ from Reference/Fixtures; compare with Reference/captures.')
    print('reproduce.py: the reference reproduces every pinned fixture.')


if __name__ == '__main__':
    main(sys.argv[1:])
