#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the script that spawns retail maps in id's server (idcapture.py), and the summary of its trace that is pinned.

Each map is spawned after the last, so every spawn after the first is a change of map. The game type is set before
some of them: it takes effect when the game registers it again. Bots are off, because the bot library comes in
Phase 14.
"""
import re
import zlib

MAPS = [('q3dm1', None), ('q3ctf1', 4), ('q3tourney2', 1), ('q3dm17', 0)]

# The rows whose text comes from the game's files. The summary keeps only their sizes and checksums.
TEXT_ROWS = ('configstring', 'variable', 'line', 'name', 'userinfo', 'servercommand', 'oob')


def steps():
    """The steps of the script."""
    steps = ['force\tbot_enable\t0', 'force\tdedicated\t1', 'serverinit']
    for name, game_type in MAPS:
        if game_type is not None:
            steps.append(f'force\tg_gametype\t{game_type}')
        steps.append(f'spawn\t{name}')
    return steps


# The player's user information, which asks for a rate and snapshots.
PLAYER = '\\name\\Alice\\rate\\25000\\snaps\\20\\model\\sarge\\handicap\\100'


def field(text):
    """Text for a script field: a backslash is written twice."""
    return text.replace('\\', '\\\\')


def joining(port, first_time, seed):
    """The steps that connect the player with a port, take the game state and enter the world with one move.

    The game state is longer than a packet; `playerfragments` sends the rest, as the server's frames would.
    """
    return [f'playerconnect\t0\t{port}\t{field(PLAYER)}', 'playersend\t0\t0\t0\t0\t0\t0', 'playerfragments\t0\t0',
            f'playersend\t0\t1\t0\t{first_time}\t16\t{seed}']


def client_steps():
    """The steps that play a loopback client on `q3dm1` (server_clients.c), with the developer's messages on.

    Each `playersend` is: player, number of moves, whether they are deltas, the first move's time, the time between
    moves and the seed the moves are drawn from. id's server takes every loopback client for the same one, so there is
    one player; more need addresses and challenges, which come in Phase 15 with pure servers, so `sv_pure` is off.
    The frame time becomes the server id, which a new player's first packet must not match.
    """
    renamed = field('userinfo "\\name\\Alicia\\rate\\500\\snaps\\45\\handicap\\150"')
    steps = ['force\tbot_enable\t0', 'force\tdedicated\t1', 'force\tsv_pure\t0', 'force\tdeveloper\t1',
             'serverinit', 'frametime\t5000', 'spawn\tq3dm1']
    steps += joining(1001, 400, 1)
    steps += ['playersend\t0\t3\t1\t416\t16\t2',
              # A command for the game, one the flood protection keeps from it, and one after a second.
              'playercommand\t0\tsay hello', 'playersend\t0\t2\t1\t464\t16\t3', 'playercommand\t0\tsay again',
              'playersend\t0\t1\t1\t496\t16\t4', 'servertime\t1500', 'playercommand\t0\tsay later',
              'playersend\t0\t1\t1\t512\t16\t5',
              # New user information with a rate, snapshots and handicap out of range, and a broadcast.
              f'playercommand\t0\t{renamed}', 'playersend\t0\t1\t1\t528\t16\t6',
              'servercommand\t-1\tprint "broadcast\\x0a"',
              # A packet for an older server id is ignored; the server id is the frame time.
              'playerserverid\t0\t1', 'playersend\t0\t1\t1\t544\t16\t7', 'playerserverid\t0\t5000',
              'playersend\t0\t1\t1\t560\t16\t8',
              # Lost commands drop the player, who is freed two seconds after the last packet; then one more packet.
              'playercommand\t0\tone', 'playerlose\t0', 'playercommand\t0\ttwo', 'playersend\t0\t1\t1\t576\t16\t9',
              'servertime\t2000', 'timeouts', 'servertime\t4000', 'timeouts', 'playersend\t0\t1\t1\t592\t16\t10']
    # Back again, too soon again, then a reconnection into the same slot after the limit, and a kick.
    steps += joining(1002, 600, 11)
    steps += [f'playerconnect\t0\t1003\t{field(PLAYER)}', 'servertime\t8000']
    steps += joining(1003, 640, 12)
    steps += ['dropclient\t0\tkicked', 'servertime\t11000', 'timeouts']
    # Leaving with a command.
    steps += joining(1004, 700, 13)
    steps += ['playercommand\t0\tdisconnect', 'playersend\t0\t1\t1\t716\t16\t14', 'servertime\t14000', 'timeouts']
    # Too many commands that the player hasn't acknowledged.
    steps += joining(1005, 800, 15)
    steps += [f'servercommand\t0\tprint "{number}"' for number in range(66)]
    steps += ['servertime\t17000', 'timeouts']
    # The server hears nothing more: the player times out after the sixth check.
    steps += joining(1006, 900, 16)
    steps += ['servertime\t300000'] + ['timeouts'] * 7
    return steps


def snapshot_steps():
    """The steps that play a loopback client on `q3dm1` for 200 server frames (server_clients.c), for T7.5.

    Before each frame the player sends three moves drawn from a new seed, acknowledging the last snapshot it had,
    and wanders the level. It loses the packets of 5 frames, so the next snapshot changes an older one, and later of
    32, so the next is sent whole. One frame comes in two parts that only together make a server frame, and a
    reliable command rides along with one snapshot. For the last 30 frames the player asks for a rate of 1,000
    bytes a second and 10 snapshots a second, which it doesn't get: a client on the loopback counts as on the local
    network, which gets a snapshot every frame. The developer's messages are on.
    """
    slow = field('userinfo "\\name\\Alice\\rate\\1000\\snaps\\10\\model\\sarge\\handicap\\100"')
    steps = ['force\tbot_enable\t0', 'force\tdedicated\t1', 'force\tsv_pure\t0', 'force\tdeveloper\t1',
             'serverinit', 'frametime\t5000', 'spawn\tq3dm1']
    steps += joining(1001, 300, 1)
    for frame in range(200):
        steps.append(f'playersend\t0\t3\t1\t{318 + 50 * frame}\t16\t{100 + frame}')
        if frame == 169:
            steps.append(f'playercommand\t0\t{slow}')
        if frame == 80:
            steps.append('servercommand\t0\tprint "snapshot\\x0a"')
        lose = int(60 <= frame < 65 or 120 <= frame < 152)
        if frame == 100:
            steps += ['serverframe\t0\t30\t0', 'serverframe\t0\t20\t0']
        else:
            steps.append(f'serverframe\t0\t50\t{lose}')
    return steps


def command_steps():
    """The steps that run the operator's commands on a server with a loopback player on `q3dm1` (server_clients.c),
    for T7.6 and T7.7.

    Every report and the commands about clients, with mistakes, while the player plays; frames at `sv_fps` 10, 0
    (which the server mends) and 20; frames of a whole second; `map_restart` at once, twice in one frame and with a
    warmup, whose `map_restart 0` the server queues; a map that isn't there, a map change, `devmap`, a restart that
    must spawn again for a new `sv_maxclients`, and `spmap`, each followed by the player joining again; then
    66 commands the player never acknowledges, which overflow its 64 and drop it; then `killserver` and commands
    with no server. The player's packets carry the server id it was last told of.
    """
    steps = ['force\tbot_enable\t0', 'force\tdedicated\t1', 'force\tsv_pure\t0', 'force\tdeveloper\t1',
             'serverinit', 'frametime\t5000', 'spawn\tq3dm1']
    steps += joining(1001, 300, 1)
    clock = {'time': 318, 'seed': 100}

    def frames(count, milliseconds=50):
        for _ in range(count):
            steps.append(f'playersend\t0\t3\t1\t{clock["time"]}\t16\t{clock["seed"]}')
            steps.append(f'serverframe\t0\t{milliseconds}\t0')
            clock['time'] += milliseconds
            clock['seed'] += 1

    def rejoin():
        # The next packet carries the old server id, so the server sends the new game state.
        steps.append(f'playersend\t0\t1\t1\t{clock["time"]}\t16\t{clock["seed"]}')
        steps.append('playerfragments\t0\t0')
        steps.append(f'playersend\t0\t1\t0\t{clock["time"] + 16}\t16\t{clock["seed"] + 1}')
        # Until a snapshot comes, id's client asks for none to delta from (CL_WritePacket, cl_input.c).
        steps.append(f'playersend\t0\t3\t0\t{clock["time"] + 50}\t16\t{clock["seed"] + 2}')
        steps.append('serverframe\t0\t50\t0')
        clock['time'] += 100
        clock['seed'] += 3

    def command(text):
        steps.append(f'operator\t0\t{text}')

    frames(5)
    for text in ['status', 'serverinfo', 'systeminfo', 'dumpuser Alice', 'dumpuser', 'sectorlist', 'heartbeat',
                 'kick', 'kick Alice', 'kick all', 'kick allbots', 'clientkick 0', 'clientkick x1', 'clientkick 5',
                 'clientkick 99', 'banUser Alice', 'banUser Bob', 'banClient 0', 'say "hello there"', 'say',
                 'STATUS']:
        command(text)
    frames(2)
    steps.append('force\tsv_fps\t10')
    frames(4)
    steps.append('force\tsv_fps\t0')
    frames(2)
    steps.append('force\tsv_fps\t20')
    frames(2)
    steps.append('serverframe\t0\t1000\t0')
    # A restart at once, then again in the same frame, which does nothing.
    steps += ['frametime\t7000']
    command('map_restart 0')
    command('map_restart 0')
    steps.append('playerserverid\t0\t7000')
    frames(3)
    # A restart after a warmup of five seconds.
    steps += ['frametime\t7500']
    command('map_restart')
    frames(2)
    steps += ['serverframe\t0\t1000\t0'] * 6
    steps += ['frametime\t9000', 'execute\t0', 'playerserverid\t0\t9000']
    frames(3)
    # Map changes, each with the player joining again.
    steps += ['frametime\t10000']
    command('map nosuchmap')
    command('map q3dm2')
    rejoin()
    frames(3)
    steps += ['frametime\t11000']
    command('devmap q3dm1')
    rejoin()
    frames(2)
    steps += ['user\tsv_maxclients\t12', 'frametime\t12000']
    command('map_restart 0')
    rejoin()
    frames(2)
    steps += ['frametime\t13000']
    command('spmap q3dm1')
    rejoin()
    frames(2)
    # More reliable commands than a client holds (64) while it sends nothing: it is dropped for the overflow.
    for number in range(66):
        command(f'say "number {number}"')
    steps.append('serverframe\t0\t50\t0')
    for text in ['killserver', 'status', 'kick Alice', 'map_restart 0', 'killserver']:
        command(text)
    return steps


def game_state_steps():
    """The steps that send game states from servers without a map (server_clients.c), for T7.3.

    The second server is full: 64 clients, every configstring and a baseline for every entity but the world.
    """
    steps = ['serverinit', 'fixture\t101\t8\t5\t40', 'fixtureclient\t5\t1234', 'servercommand\t5\tprint "one"',
             'servercommand\t5\tcs 3 "two"', 'gamestate\t5']
    steps += ['nextfragment\t5'] * 6
    steps += ['fixture\t202\t64\t1\t1', 'fixtureclient\t63\t4321', 'gamestate\t63']
    steps += ['nextfragment\t63'] * 12
    return steps


def game_state_script():
    """The script of `server-game-state.txt`."""
    return '\n'.join(game_state_steps()) + '\n'


def summary_row(row):
    """A row of the trace with any game text in it replaced by its size and CRC-32.

    A row keeps the numbers or name in front of its text. What was printed is split into lines first. The lines
    `Cvar_Set2` prints for developers are left out: the port sets variables in silence on purpose
    (`DIFFERENCES.md`).
    """
    label, _, rest = row.partition(b'\t')
    if label == b'print':
        lines = re.split(rb'\\x0a', rest)
        lines = lines[:-1] if lines and not lines[-1] else lines
        return [summary_row(b'line\t' + line)[0] for line in lines if not line.startswith(b'Cvar_Set2: ')]
    if label.decode() not in TEXT_ROWS:
        return [row]
    key, text = (b'', rest) if label == b'line' else rest.rsplit(b'\t', 1) if b'\t' in rest else (rest, b'')
    fields = ([key] if label != b'line' else []) + [str(len(text)).encode(), b'%08x' % zlib.crc32(text)]
    return [b'\t'.join([label] + fields)]


def summary(trace):
    """The summary of a whole trace."""
    return b''.join(row + b'\n' for line in trace.splitlines() for row in summary_row(line))
