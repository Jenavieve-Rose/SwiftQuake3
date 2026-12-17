#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the script of the match of bots in id's server (idcapture-server-bots, server_bots.c), and the summary of its
trace that is pinned, for T14.6.

Three retail bots play deathmatch on `q3dm1` for 2,000 server frames of 50 milliseconds: Sarge at skill 3, Visor at 4
and Doom at 5, added with the game's own `addbot`. The server is dedicated, pure files are off, and the bot library's
rand starts from seed 1. The game's own random numbers start from the seed the server gives it, which comes from the
capture program's clock and is the same every run. Nothing else changes between runs: a run with the C library's
allocator filling new and freed memory gives the same trace.

The whole trace is 11 MB, and its text comes from the game's files, so it is kept in `captures/` and only a summary is
pinned (`summary`).
"""
import zlib

import server

BOTS = [('sarge', 3), ('visor', 4), ('doom', 5)]
FRAMES = 2000
FRAME_MSEC = 50
BOT_RANDOM_SEED = 1

# Every so many frames the summary keeps every client's row, and every so many more every entity's too. The last
# frame is kept whole as well.
CLIENT_EVERY = 10
ENTITY_EVERY = 200

# The rows that describe one frame's state, after its `frame` row.
STATE_ROWS = (b'entity', b'client')


def steps():
    """The steps of the script, after the file system is mounted."""
    steps = ['force\tbot_enable\t1', 'force\tdedicated\t1', 'force\tsv_pure\t0', 'force\tg_gametype\t0',
             'force\tfraglimit\t20', 'force\ttimelimit\t0', 'force\tsv_fps\t20', f'botrandom\t{BOT_RANDOM_SEED}',
             'serverinit', 'frametime\t5000', 'spawn\tq3dm1']
    steps += [f'botcommand\taddbot {name} {skill}' for name, skill in BOTS]
    steps.append(f'matchframes\t{FRAMES}\t{FRAME_MSEC}')
    return steps


def text_row(row):
    """A row of the trace with any game text replaced by its size and CRC-32, as server.py does; a bot's command
    keeps its client's number."""
    label, _, rest = row.partition(b'\t')
    if label == b'botcommand':
        client, _, text = rest.partition(b'\t')
        return [b'botcommand\t%s\t%d\t%08x' % (client, len(text), zlib.crc32(text))]
    return server.summary_row(row)


def summary(trace):
    """The summary of a whole trace.

    Before the match, every row as server.py summarises it. In the match, each frame is the summarised text rows
    that came before it (what the game printed and the bots' commands), then `frame <number> <time> <crc>`, where the
    CRC-32 is of the bytes of the frame's `frame`, `entity` and `client` rows, each with its line feed. Every
    CLIENT_EVERY-th frame keeps its `client` rows, every ENTITY_EVERY-th its `entity` rows too, and so does the last.
    At the end, `score <client> <score>` for each client.
    """
    lines = trace.splitlines()
    out = []
    index = 0
    while index < len(lines) and not lines[index].startswith(b'> matchframes'):
        out += text_row(lines[index])
        index += 1
    last_clients = []
    while index < len(lines):
        line = lines[index]
        if not line.startswith(b'frame\t'):
            out += text_row(line) if not line.startswith(b'> ') else [line]
            index += 1
            continue
        state = [line]
        index += 1
        while index < len(lines) and lines[index].split(b'\t', 1)[0] in STATE_ROWS:
            state.append(lines[index])
            index += 1
        _, number, time = line.split(b'\t')
        frame = int(number)
        crc = zlib.crc32(b''.join(row + b'\n' for row in state))
        out.append(b'frame\t%s\t%s\t%08x' % (number, time, crc))
        is_last = frame == FRAMES - 1
        clients = [row for row in state if row.startswith(b'client\t')]
        if frame % ENTITY_EVERY == 0 or is_last:
            out += [row for row in state if row.startswith(b'entity\t')]
        if frame % CLIENT_EVERY == 0 or is_last:
            out += clients
        last_clients = clients
    for row in last_clients:
        fields = row.split(b'\t')
        out.append(b'score\t%s\t%s' % (fields[1], fields[-1]))
    return b''.join(row + b'\n' for row in out)
