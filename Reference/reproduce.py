#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build the references, run their captures and check every pinned fixture byte for byte.

    reproduce.py            build, capture into Reference/captures, compare with the pinned fixtures
    reproduce.py --pin      also write the captures over the fixtures (review the diff before committing)
    reproduce.py --no-build reuse the ioquake3 binaries already in Reference/build
    reproduce.py --id-only  only the captures from id's own C files, which need no retail data or cmake

There are two references: id's own C files under a small capture program (idcapture.py), and ioquake3
(build.py) for what needs a whole engine. A fixture lives in the test target that reads it.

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

import aasmove
import aasreach
import aasroute
import audio
import build
import client
import deflate
import idcapture
import protocol71
import screen
import server

HERE = Path(__file__).resolve().parent
ENGINE_TESTS = HERE.parent / 'Engine/Tests'
# Where each fixture is pinned: beside the tests that read it, or in Fixtures when only this script does.
FIXTURE_FOLDERS = {
    HERE / 'Fixtures': ['reference-identity.tsv'],
    ENGINE_TESTS / 'Quake3FoundationTests/Fixtures': ['math.txt', 'script-tokens.txt', 'text.txt'],
    ENGINE_TESTS / 'Quake3CommandsTests/Fixtures': [
        'command-buffer.txt', 'command-tokens.tsv', 'cvar-limit.txt', 'cvars.txt', 'edit-field.txt', 'keys.txt'],
    ENGINE_TESTS / 'Quake3FileSystemTests/Fixtures': [
        'deflate.tsv', 'files-handles.txt', 'files-pure.txt', 'files-search.txt'],
    ENGINE_TESTS / 'Quake3AssetsTests/Fixtures': [
        'assets-images.txt', 'assets-materials.txt', 'assets-models.txt', 'retail-assets.tsv'],
    ENGINE_TESTS / 'Quake3CollisionTests/Fixtures': ['collision.txt', 'retail-collision.tsv'],
    ENGINE_TESTS / 'Quake3VMTests/Fixtures': [
        'virtual-machine.txt', 'operations.qvm', 'sequences.qvm', 'faults.qvm', 'retail-virtual-machine.txt'],
    ENGINE_TESTS / 'Quake3NetworkingTests/Fixtures': [
        'network.txt', 'protocol-71.txt', 'retail-game-state.txt'],
    ENGINE_TESTS / 'Quake3ServerTests/Fixtures': [
        'world.txt', 'retail-server.txt', 'server-game-state.txt', 'retail-clients.txt', 'retail-snapshots.txt',
        'retail-commands.txt',
        'retail-bot-match.txt'],
    ENGINE_TESTS / 'Quake3ClientTests/Fixtures': [
        'retail-demo.txt', 'retail-timedemo.txt', 'retail-damaged-demos.txt', 'client-input.txt', 'assets-roq.txt',
        'retail-roq.tsv'],
    ENGINE_TESTS / 'Quake3HostTests/Fixtures': ['host-clock.txt', 'startup.txt'],
    ENGINE_TESTS / 'Quake3AudioTests/Fixtures': ['retail-director.txt', 'director-script.txt'],
    ENGINE_TESTS / 'Quake3BotLibraryTests/Fixtures': ['bots-aas.txt', 'retail-aas.tsv', 'bots-script.txt',
        'bots-precompiler.txt', 'bots-structures.txt', 'bots-handles.txt', 'retail-bot-scripts.tsv',
        'bots-movement.txt',
        'retail-aas-movement.tsv',
        'bots-routing.txt',
        'retail-routing.tsv',
        'retail-reach.tsv',
        'bots-weights.txt',
        'retail-bot-ai.tsv',
        'bots-chat.txt',
        'retail-bot-chat.tsv',
        'bots-goals.txt',
        'retail-bot-goals.tsv'],
    ENGINE_TESTS / 'Quake3GameTests/Fixtures': ['movement.tsv', 'retail-movement.tsv', 'movement-library.txt'],
    ENGINE_TESTS / 'Quake3MetalRendererTests/Fixtures': ['assets-deforms.txt', 'assets-sky.txt', 'assets-fog.txt', 'assets-portal.txt', 'assets-flares.txt', 'assets-shaders.txt', 'assets-stages.txt', 'assets-textures.txt', 'assets-world.txt', 'retail-materials.tsv',
                                                         'retail-textures.tsv', 'retail-world.tsv'],
}
FIXTURES = {name: folder / name for folder, names in FIXTURE_FOLDERS.items() for name in names}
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


def run_reference(program, base_game, work, commands):
    """Runs the reference once without a window, with the injected seed and clock, and returns its log.

    `commands` is a list of console commands, each a list of words, run in order before `quit`.
    """
    base_path, home_path = work / 'base', work / 'home'
    (base_path / 'baseq3').mkdir(parents=True)
    home_path.mkdir()
    for archive in ID_ARCHIVES:
        (base_path / 'baseq3' / archive).symlink_to((base_game / archive).resolve())

    arguments = ['+set', 'fs_basepath', base_path, '+set', 'fs_homepath', home_path, '+set', 'net_enabled', '0',
                 '+set', 'dedicated', '1']
    for command in commands:
        arguments += ['+' + command[0], *command[1:]]
    result = subprocess.run([program, *arguments, '+quit'], stdin=subprocess.DEVNULL, capture_output=True,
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


def capture_network(client, base_game):
    """Runs the script of protocol 71 and returns {fixture name: captured bytes}. Only the client has both ends."""
    with tempfile.TemporaryDirectory(prefix='sq3-reference-') as work:
        work = Path(work)
        (work / 'script.txt').write_text(protocol71.script())
        log = run_reference(client, base_game, work, [
            ['map', 'q3dm1'], ['sq3_network', work / 'script.txt', work / 'protocol-71.txt']])
        (CAPTURES / 'network.log').write_text(log)
        return {'protocol-71.txt': (work / 'protocol-71.txt').read_bytes()}


def capture_id():
    """Builds id's C files with the capture program and returns {fixture name: captured bytes}."""
    program = idcapture.build()
    with tempfile.TemporaryDirectory(prefix='sq3-id-') as work:
        return idcapture.capture(program, Path(work))


def capture_retail():
    """Runs the owner's assets, maps and game modules through id's code and returns {fixture name: captured bytes}."""
    base_game = retail_base_game()
    if base_game is None:
        sys.exit('No retail data: set SWIFTQUAKE3_DATA, or leave the retail captures out with --id-only.')
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        trace, summary = idcapture.capture_retail(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        collisions, collision_summary = idcapture.capture_retail_collision(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        machine = idcapture.capture_retail_virtual_machine(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        game_state = idcapture.capture_retail_network(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        servers, server_summary = idcapture.capture_retail_server(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        clients, client_summary = idcapture.capture_retail_server(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            server.client_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        snapshots, snapshot_summary = idcapture.capture_retail_server(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            server.snapshot_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        commands, command_summary = idcapture.capture_retail_server(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            server.command_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        bot_match, bot_match_summary = idcapture.capture_retail_bot_match(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        textures, texture_summary = idcapture.capture_retail_textures(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        materials, material_summary = idcapture.capture_retail_materials(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        worlds, world_summary = idcapture.capture_retail_world(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        films, film_summary = idcapture.capture_retail_films(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        navigation, navigation_summary = idcapture.capture_retail_aas(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        predictions, prediction_summary = idcapture.capture_retail_aas(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            aasmove.retail_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        routes, route_summary = idcapture.capture_retail_aas(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            aasroute.retail_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        reaches, reach_summary = idcapture.capture_retail_aas(
            HERE / 'build/id/idcapture', [base_game / name for name in aasreach.ARCHIVES], Path(work),
            aasreach.retail_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        bot_scripts, bot_script_summary = idcapture.capture_retail_bot_scripts(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        bot_ai, bot_ai_summary = idcapture.capture_retail_bot_ai(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        bot_chat, bot_chat_summary = idcapture.capture_retail_bot_chat(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        bot_goals, bot_goal_summary = idcapture.capture_retail_bot_goals(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        movements, movement_summary = idcapture.capture_retail_movement(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work))
    client_traces = {}
    for fixture, steps, damaged, calls in [('retail-demo.txt', client.demo_steps(), False, True),
                                        ('retail-timedemo.txt', client.timedemo_steps(), False, True),
                                        ('retail-damaged-demos.txt', client.damaged_steps(), True, True),
                                        ('client-input.txt', client.input_steps(), False, False)]:
        with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
            client_traces[fixture] = idcapture.capture_retail_client(
                HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work), steps, damaged,
                calls)
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        director, _ = idcapture.capture_retail_client(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            client.director_steps())
    with tempfile.TemporaryDirectory(prefix='sq3-retail-') as work:
        director_script, _ = idcapture.capture_retail_client(
            HERE / 'build/id/idcapture', [base_game / name for name in ID_ARCHIVES], Path(work),
            client.director_script_steps())
    # The whole traces come from the game's files, so they stay in the ignored folder, for finding a difference.
    CAPTURES.mkdir(exist_ok=True)
    (CAPTURES / 'retail-assets.txt').write_bytes(trace)
    (CAPTURES / 'retail-collision.txt').write_bytes(collisions)
    (CAPTURES / 'retail-server.txt').write_bytes(servers)
    (CAPTURES / 'retail-clients.txt').write_bytes(clients)
    (CAPTURES / 'retail-snapshots.txt').write_bytes(snapshots)
    (CAPTURES / 'retail-commands.txt').write_bytes(commands)
    # The pinned summary takes this name in captures/, so the whole match keeps a name of its own.
    (CAPTURES / 'retail-bot-match-whole.txt').write_bytes(bot_match)
    (CAPTURES / 'retail-movement.txt').write_bytes(movements)
    (CAPTURES / 'retail-aas.txt').write_bytes(navigation)
    (CAPTURES / 'retail-aas-movement.txt').write_bytes(predictions)
    (CAPTURES / 'retail-routing.txt').write_bytes(routes)
    (CAPTURES / 'retail-reach.txt').write_bytes(reaches)
    (CAPTURES / 'retail-bot-scripts.txt').write_bytes(bot_scripts)
    (CAPTURES / 'retail-bot-ai.txt').write_bytes(bot_ai)
    (CAPTURES / 'retail-bot-chat.txt').write_bytes(bot_chat)
    (CAPTURES / 'retail-bot-goals.txt').write_bytes(bot_goals)
    for name, (whole, _) in client_traces.items():
        (CAPTURES / name.replace('.txt', '-whole.txt')).write_bytes(whole)
    (CAPTURES / 'retail-textures.txt').write_bytes(textures)
    (CAPTURES / 'retail-materials.txt').write_bytes(materials)
    (CAPTURES / 'retail-world.txt').write_bytes(worlds)
    (CAPTURES / 'retail-roq.txt').write_bytes(films)
    return {'retail-assets.tsv': summary, 'retail-collision.tsv': collision_summary,
            'retail-virtual-machine.txt': machine, 'retail-game-state.txt': game_state,
            'retail-server.txt': server_summary, 'retail-clients.txt': client_summary,
            'retail-snapshots.txt': snapshot_summary, 'retail-commands.txt': command_summary,
            'retail-bot-match.txt': bot_match_summary,
            'retail-movement.tsv': movement_summary, 'retail-textures.tsv': texture_summary,
            'retail-materials.tsv': material_summary, 'retail-world.tsv': world_summary,
            'retail-roq.tsv': film_summary,
            'retail-aas.tsv': navigation_summary,
            'retail-aas-movement.tsv': prediction_summary,
            'retail-routing.tsv': route_summary,
            'retail-reach.tsv': reach_summary,
            'retail-bot-scripts.tsv': bot_script_summary,
            'retail-bot-ai.tsv': bot_ai_summary,
            'retail-bot-chat.tsv': bot_chat_summary,
            'retail-bot-goals.tsv': bot_goal_summary,
            'retail-director.txt': client.director_rows(director),
            'director-script.txt': client.director_rows(director_script)} | {name: summary for name, (_, summary) in client_traces.items()}


def capture_ioquake3(use_built_binaries):
    """Builds ioquake3, runs its capture commands and returns {fixture name: captured bytes}."""
    base_game = retail_base_game()
    if base_game is None:
        sys.exit('No retail data: set SWIFTQUAKE3_DATA to a baseq3 folder holding pak0.pk3 … pak8.pk3, '
                 'or keep it in Game3/baseq3 above the project. The reference cannot start without it.')
    binaries = ({name: HERE / 'build/cmake/Release' / name for name in ('ioq3ded', 'ioquake3')}
                if use_built_binaries else build.build())
    for binary in binaries.values():
        print(subprocess.run([binary, '--version'], check=True, capture_output=True, text=True).stdout.strip())
    # The main menu's screenshot (T9.6) is retail art: it stays in Reference/captures and is never pinned.
    (CAPTURES / 'menu.log').write_text(
        screen.capture_menu(binaries['ioquake3'], base_game, ID_ARCHIVES, CAPTURES))
    # So are q3dm1's views (T10.5).
    (CAPTURES / 'views.log').write_text(
        screen.capture_views(binaries['ioquake3'], base_game, ID_ARCHIVES, CAPTURES))
    # And T11.5's probes of the sky, fog, mirrors, portals and rails.
    (CAPTURES / 'probes.log').write_text(
        screen.capture_probes(binaries['ioquake3'], base_game, ID_ARCHIVES, CAPTURES))
    # The OpenAL reference (T12.9) is a second build of the client, with ioquake3's OpenAL back end; its run is not
    # repeatable as a whole, so it stays in Reference/captures too.
    openal = HERE / 'build/openal/cmake/Release/ioquake3'
    if not use_built_binaries:
        openal = build.build(HERE / 'build/openal', openal=True)['ioquake3']
    (CAPTURES / 'openal.log').write_text(audio.capture_openal(openal, base_game, ID_ARCHIVES, CAPTURES))
    return capture(binaries['ioq3ded'], base_game) | capture_network(binaries['ioquake3'], base_game)


def matches_fixture(name, captured, pin):
    """Saves a capture, pins it when asked, and returns whether it equals the pinned fixture."""
    CAPTURES.mkdir(exist_ok=True)
    (CAPTURES / name).write_bytes(captured)
    fixture = FIXTURES[name]
    if pin:
        fixture.parent.mkdir(parents=True, exist_ok=True)
        fixture.write_bytes(captured)
    matches = fixture.is_file() and fixture.read_bytes() == captured
    print(f'  {"ok      " if matches else "MISMATCH"} {name} ({len(captured.splitlines())} rows)')
    return matches


def main(arguments):
    captures = capture_id() | {'deflate.tsv': deflate.capture()}
    if '--id-only' not in arguments:
        captures |= capture_retail() | capture_ioquake3('--no-build' in arguments)
        if unmade := FIXTURES.keys() - captures.keys():
            sys.exit(f'No capture makes {", ".join(sorted(unmade))}.')
    mismatched = [name for name, captured in captures.items() if not matches_fixture(name, captured, '--pin' in arguments)]
    if mismatched:
        sys.exit(f'{len(mismatched)} capture(s) differ from the pinned fixtures; compare with Reference/captures.')
    print('reproduce.py: every capture reproduces its pinned fixture.')


if __name__ == '__main__':
    main(sys.argv[1:])
