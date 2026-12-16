#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the scripts that run id's client (idcapture.py, id/client.c), the damaged copies of the retail recording
that some of them play, and the summaries of their traces that are pinned.

    demo_steps()       plays `demos/four.dm_68` (pak8) in real time, one 50 ms frame at a time (T8.5)
    timedemo_steps()   plays it again as a timedemo, a message a frame (T8.6)
    damaged_steps()    plays the damaged copies of its start as timedemos (T8.2, T8.6)
    input_steps()      keys, mouse and joystick on a connection with no server, with the variables that change the
                       commands and how often they are sent (T8.3)

The Swift tests make the same damaged copies with the same rules, so this file and `DamagedDemo.swift` in
`Quake3ClientTests` change together.
"""
import re
import struct
import zlib

DEMO = 'demos/four.dm_68'
# How many messages of the recording the damaged copies keep: enough to be well into the game.
KEPT_MESSAGES = 150


def messages(recording):
    """The messages of a recording: (sequence, body) pairs, without the end mark."""
    found, offset = [], 0
    while offset + 8 <= len(recording):
        sequence, length = struct.unpack_from('<ii', recording, offset)
        if length == -1:
            break
        found.append((sequence, recording[offset + 8:offset + 8 + length]))
        offset += 8 + length
    return found


def recording(found, end=True):
    """A recording made of messages, with the end mark (a length of -1) unless `end` is false."""
    data = b''.join(struct.pack('<ii', sequence, len(body)) + body for sequence, body in found)
    return data + (struct.pack('<ii', -1, -1) if end else b'')


def damaged(original):
    """The damaged copies of the start of the recording, by file name under `demos/`.

    - `start`: the first messages, whole: what the others are compared with.
    - `lostone`: message 40 is missing, so the next snapshot's delta is from a frame never parsed.
    - `lostmany`: messages 60 to 99 are missing, so the next delta is from a frame too old.
    - `truncated`: stops in the middle of message 100.
    - `oversized`: message 100 claims to be longer than a message can be.
    - `garbage`: message 100's bytes are replaced by a pattern, byte i being (i * 37 + 11) & 255.
    """
    kept = messages(original)[:KEPT_MESSAGES]
    sequence, body = kept[100]
    garbage = bytes((index * 37 + 11) & 255 for index in range(len(body)))
    cut = recording(kept[:100], end=False)
    oversized = cut + struct.pack('<ii', sequence, 16385) + body
    return {
        'start.dm_68': recording(kept),
        'lostone.dm_68': recording(kept[:40] + kept[41:]),
        'lostmany.dm_68': recording(kept[:60] + kept[100:]),
        'truncated.dm_68': cut + struct.pack('<ii', sequence, len(body)) + body[:len(body) // 2],
        'oversized.dm_68': oversized,
        'garbage.dm_68': recording(kept[:100] + [(sequence, garbage)] + kept[101:]),
    }


def demo_steps():
    """Plays the retail recording in real time, then a few frames of the main menu it ends in."""
    return ['clientinit', f'clientcommand\tdemo {DEMO.removeprefix("demos/")}', 'clientframe\t50\t1290']


def timedemo_steps():
    """Plays the retail recording as a timedemo, which reads a message a frame whatever the time."""
    return ['clientinit', 'clientcommand\ttimedemo 1', f'clientcommand\tdemo {DEMO.removeprefix("demos/")}',
            'clientframe\t50\t1280']


def damaged_steps():
    """Plays each damaged copy as a timedemo, to its end or its error, each from the main menu."""
    steps = ['clientinit', 'clientcommand\ttimedemo 1']
    for name in DAMAGED_NAMES:
        steps += [f'clientcommand\tdemo {name}', f'clientframe\t50\t{KEPT_MESSAGES + 20}']
    return steps


# The damaged copies, in the order they are played.
DAMAGED_NAMES = ['start.dm_68', 'lostone.dm_68', 'lostmany.dm_68', 'truncated.dm_68', 'oversized.dm_68',
                 'garbage.dm_68']

# Key numbers (keycodes.h): w, a, d, s, space, c, shift, ctrl, mouse 1 and 2, and the arrow and page keys.
KEY_W, KEY_A, KEY_D, KEY_S, KEY_SPACE, KEY_C = 119, 97, 100, 115, 32, 99
KEY_SHIFT, KEY_CTRL, KEY_MOUSE1, KEY_MOUSE2 = 138, 137, 178, 179
KEY_ARROW_LEFT, KEY_ARROW_RIGHT, KEY_PAGE_UP = 134, 135, 142


def input_steps():
    """Keys, mouse and joystick on a connection with no server, through the client's own bindings.

    First over the loopback, where every frame sends a packet; then to an internet address, where `cl_maxpackets`
    holds packets back and `cl_packetdup` repeats commands. Times are the client's own clock, which starts at 0.
    """
    binds = ('bind w +forward; bind s +back; bind a +moveleft; bind d +moveright; bind SPACE +moveup; '
             'bind c +movedown; bind SHIFT +speed; bind CTRL +strafe; bind MOUSE1 +attack; bind MOUSE2 +button2; '
             'bind LEFTARROW +left; bind RIGHTARROW +right; bind PGUP +lookup; bind PGDN +lookdown')
    steps = ['clientinit', f'clientcommand\t{binds}']

    def key(number, down, time):
        steps.append(f'clientkey\t{number}\t{int(down)}\t{time}')

    def send(msec, count=1):
        steps.append(f'clientsend\t{msec}\t{count}')

    def session(remote):
        steps.append(f'fakeconnect\t4660\t100\t5\t7000\t20000{"	remote" if remote else ""}')
        steps.append('clientcmdvalue\t5\t1')
        send(16, 2)
        # Forward part of a frame, then whole frames; a second key on the same button, and both up.
        key(KEY_W, True, steps_time(steps) + 6)
        send(16, 3)
        key(KEY_A, True, steps_time(steps) + 3)
        key(KEY_D, True, steps_time(steps) + 9)
        send(16, 2)
        key(KEY_A, False, steps_time(steps) + 4)
        key(KEY_D, False, steps_time(steps) + 5)
        key(KEY_W, False, steps_time(steps) + 12)
        send(16)
        # Running is off, then the speed key runs; strafing turns the arrow keys into side moves.
        steps.append('clientcommand\tset cl_run 0')
        key(KEY_S, True, steps_time(steps) + 2)
        send(16, 2)
        key(KEY_SHIFT, True, steps_time(steps) + 1)
        send(16, 2)
        key(KEY_SHIFT, False, steps_time(steps) + 1)
        key(KEY_S, False, steps_time(steps) + 1)
        steps.append('clientcommand\tset cl_run 1')
        key(KEY_CTRL, True, steps_time(steps) + 1)
        steps.append(f'clientkey\t{KEY_ARROW_LEFT}\t1\t{steps_time(steps) + 2}')
        send(16, 2)
        steps.append(f'clientkey\t{KEY_ARROW_LEFT}\t0\t{steps_time(steps) + 2}')
        key(KEY_CTRL, False, steps_time(steps) + 3)
        # Turning and looking by keys, with the speed key's faster turns.
        steps.append(f'clientkey\t{KEY_ARROW_RIGHT}\t1\t{steps_time(steps) + 1}')
        key(KEY_SHIFT, True, steps_time(steps) + 8)
        steps.append(f'clientkey\t{KEY_PAGE_UP}\t1\t{steps_time(steps) + 4}')
        send(16, 3)
        steps.append(f'clientkey\t{KEY_ARROW_RIGHT}\t0\t{steps_time(steps) + 1}')
        steps.append(f'clientkey\t{KEY_PAGE_UP}\t0\t{steps_time(steps) + 1}')
        key(KEY_SHIFT, False, steps_time(steps) + 1)
        # Jumping, crouching, buttons, a press shorter than a frame, and a key typed at the console.
        key(KEY_SPACE, True, steps_time(steps) + 1)
        key(KEY_MOUSE1, True, steps_time(steps) + 2)
        key(KEY_MOUSE1, False, steps_time(steps) + 5)
        send(16)
        key(KEY_SPACE, False, steps_time(steps) + 1)
        key(KEY_C, True, steps_time(steps) + 1)
        key(KEY_MOUSE2, True, steps_time(steps) + 1)
        send(16, 2)
        key(KEY_C, False, steps_time(steps) + 1)
        key(KEY_MOUSE2, False, steps_time(steps) + 1)
        steps.append('clientcommand\t+moveup')
        send(16)
        steps.append('clientcommand\t-moveup')
        # The mouse, raw and filtered, with acceleration, a sensitivity from the game, strafing and looking.
        steps.append(f'clientmouse\t7\t-4\t{steps_time(steps)}')
        send(16)
        steps.append(f'clientmouse\t-30\t12\t{steps_time(steps)}')
        steps.append(f'clientmouse\t3\t1\t{steps_time(steps)}')
        send(16)
        steps.append('clientcommand\tset m_filter 1; set cl_mouseAccel 0.5; set sensitivity 7')
        steps.append(f'clientmouse\t11\t-9\t{steps_time(steps)}')
        send(16, 2)
        steps.append('clientcmdvalue\t5\t0.25')
        steps.append(f'clientmouse\t40\t40\t{steps_time(steps)}')
        send(16)
        steps.append('clientcommand\tset cl_freelook 0')
        steps.append(f'clientmouse\t-6\t20\t{steps_time(steps)}')
        send(16)
        steps.append('clientcommand\t+mlook')
        steps.append(f'clientmouse\t-6\t20\t{steps_time(steps)}')
        send(16)
        steps.append('clientcommand\t-mlook')
        key(KEY_CTRL, True, steps_time(steps) + 1)
        steps.append(f'clientmouse\t25\t-25\t{steps_time(steps)}')
        send(16)
        key(KEY_CTRL, False, steps_time(steps) + 1)
        steps.append('clientcommand\tset m_filter 0; set cl_mouseAccel 0; set sensitivity 5; set cl_freelook 1')
        steps.append('clientcmdvalue\t5\t1')
        # Looking more than 90 degrees in one frame is held to 90.
        steps.append(f'clientmouse\t0\t2000\t{steps_time(steps)}')
        send(16)
        # The joystick: moves, then turns, then looks with the look key, and strafes.
        for axis, value in [(0, 60), (1, -90), (2, 127), (3, 0)]:
            steps.append(f'clientjoystick\t{axis}\t{value}\t{steps_time(steps)}')
        send(16, 2)
        steps.append('clientcommand\t+mlook')
        key(KEY_CTRL, True, steps_time(steps) + 1)
        send(16)
        key(KEY_CTRL, False, steps_time(steps) + 1)
        steps.append('clientcommand\t-mlook')
        for axis in range(4):
            steps.append(f'clientjoystick\t{axis}\t0\t{steps_time(steps)}')
        # A long frame (more than 200 ms counts as 200) and a frame of no time.
        key(KEY_W, True, steps_time(steps) + 1)
        send(400)
        send(0)
        key(KEY_W, False, steps_time(steps))
        send(16)

    session(False)
    # The internet: packets at most cl_maxpackets a second (held to 15 to 125), each repeating cl_packetdup
    # earlier packets' commands (held to 0 to 5), and none without delta when cl_nodelta is set.
    session(True)
    for setting, frames in [('cl_maxpackets 30', 8), ('cl_maxpackets 5', 8), ('cl_maxpackets 200', 8),
                            ('cl_packetdup 3', 6), ('cl_packetdup 9', 4), ('cl_packetdup -1', 4),
                            ('cl_nodelta 1', 3), ('cl_maxpackets 125; cl_packetdup 1; cl_nodelta 0', 3)]:
        steps.append(f'clientcommand\tset {setting.replace("; ", "; set ")}')
        send(8, frames)
    return steps



def steps_time(steps):
    """The client's clock after the steps so far: the sum of the sends' frame times. A connection doesn't reset it."""
    time = 0
    for step in steps:
        fields = step.split('\t')
        if fields[0] == 'clientsend':
            time += int(fields[1]) * (int(fields[2]) if len(fields) > 2 else 1)
    return time


def summary(trace, calls=True):
    """The summary of a client trace: its rows of numbers as they are, and each step's or frame's calls, unless
    `calls` is false.

    The renderer's and the sound system's calls are each replaced by one row per frame (and one for the rest of a
    step): how many there were and the CRC-32 of their text. What was printed is left out: what of it the player
    sees is drawn by those calls (the console and its notify lines). Steps that only set up keep their line.
    """
    rows, drawn, sounds = [], [], []
    keeps_calls = calls

    def flush():
        if drawn and keeps_calls:
            rows.append(b'calls\t%d\t%08x' % (len(drawn), zlib.crc32(b'\n'.join(drawn))))
        if sounds and keeps_calls:
            rows.append(b'sounds\t%d\t%08x' % (len(sounds), zlib.crc32(b'\n'.join(sounds))))
        drawn.clear()
        sounds.clear()

    for line in trace.splitlines():
        label = line.partition(b'\t')[0]
        if label == b'call':
            drawn.append(line)
        elif label == b'sound':
            sounds.append(line)
        elif label == b'print':
            continue
        else:
            # A frame's calls come before its frame row; the rest of a step's before the next step.
            if label in (b'frame', b'>') or line.startswith(b'> '):
                flush()
            rows.append(line)
    flush()
    return b''.join(row + b'\n' for row in rows)


def director_steps():
    """Plays the retail recording with id's own sound rules as well (id/client_director.c)."""
    return ['sounddirector', *demo_steps()]


# Sounds the director script registers: short and long effects, then fillers for running out of channels.
DIRECTOR_SOUNDS = ['sound/feedback/one.wav', 'sound/feedback/fight.wav', 'sound/items/flight.wav',
                   'sound/items/haste.wav', 'sound/items/regen.wav', 'sound/feedback/missing.wav',
                   *[f'sound/feedback/{name}.wav' for name in
                     ['1_frag', '1_minute', '2_frags', '3_frags', '5_minute', 'assist', 'defense', 'denied',
                      'excellent', 'humiliation', 'impressive', 'lostlead', 'prepare', 'sudden_death', 'takenlead',
                      'three', 'tiedlead', 'two']],
                   *[f'sound/items/{name}.wav' for name in
                     ['airout', 'damage2', 'damage3', 'holdable', 'invisibility', 'l_health', 'm_health',
                      'n_health', 'poweruprespawn', 'protect', 'protect3', 'quaddamage', 'regeneration', 'respawn1',
                      's_health', 'use_medkit']]]


def director_script_steps():
    """Drives id's sound rules through what the recording never reaches (T12.2): starts too soon after the same
    sound, too many copies, handles out of range, fixed origins, sounds ending, running out of channels with
    stealing from the same entity and from others, a listener's channels everywhere (id's read past the end) and
    a sound dropped, loops merged with and without Doppler, and muting."""
    def words(*values):
        return [f'{struct.unpack("<I", struct.pack("<f", value))[0]:08x}' for value in values]

    steps = ['sounddirector']
    time = 0

    def call(*fields):
        steps.append('\t'.join(['soundcall', *map(str, fields)]))

    def clock(milliseconds):
        nonlocal time
        time = milliseconds
        steps.append(f'soundclock\t{time}')

    def listen(entity, origin=(0, 0, 0), axis=((1, 0, 0), (0, 1, 0), (0, 0, 1))):
        call('respatialize', entity, *words(*origin), *[word for row in axis for word in words(*row)])

    call('beginregistration')
    for name in DIRECTOR_SOUNDS:
        call('register', name)
    one, fight, flight, haste, regen, missing = range(1, 7)
    fillers = list(range(7, len(DIRECTOR_SOUNDS) + 1))
    listen(0)
    # The same sound again within 50 milliseconds, then copies up to the limit and past it.
    for milliseconds in [1000, 1010, 1060, 1120, 1180, 1240, 1300, 1360, 1420]:
        clock(milliseconds)
        call('start', 'none', 5, 1, one)
    for milliseconds in range(1500, 2200, 60):
        clock(milliseconds)
        call('startlocal', one, 6)
    # Handles out of range, a fixed origin, an entity's own position, the missing (default) sound.
    clock(2300)
    call('start', 'none', 5, 1, 999)
    call('startlocal', -1, 6)
    call('start', *words(100, 200, 0), 7, 2, fight)
    call('entityposition', 8, *words(-500, 30, 10))
    call('start', 'none', 8, 3, fight)
    call('start', *words(3000, -40, 0), 1024, 0, missing)
    listen(0, (10, 20, 30), ((0.6, 0.8, 0), (-0.8, 0.6, 0), (0, 0, 1)))
    # The card moves on and short sounds end.
    for milliseconds in [2400, 2500, 3000, 4500, 6000]:
        clock(milliseconds)
        call('update')
    # More sounds than channels: other entities' oldest first, then the same entity's own.
    for index in range(120):
        clock(7000 + index)
        call('start', 'none', 10 + index, 7 if index % 9 == 0 else 1, fillers[index % len(fillers)])
    clock(7200)
    call('start', 'none', 10, 1, one)
    call('start', 'none', 129, 1, fight)
    listen(0, (50, 50, 0))
    # Every channel the listener's: id reads past the end and finds the loop channels, whose entity is 0.
    call('stopall')
    for index in range(150):
        clock(8000 + index)
        call('startlocal', fillers[index % len(fillers)], index % 8)
    clock(8200)
    call('start', 'none', 50, 1, fight)
    # The listener is entity 3 now, so the loop channels don't match and the sound is dropped.
    listen(3)
    call('stopall')
    for index in range(150):
        clock(8300 + index)
        call('start', 'none', 3, index % 8, fillers[index % len(fillers)])
    clock(8500)
    call('start', 'none', 50, 1, fight)
    # Loops: two of a sound merged, Doppler from movement, a real loop, frames and clearing.
    call('stopall')
    listen(0)
    for frame in range(4):
        clock(9000 + 50 * frame)
        call('clearloops', 0)
        call('addloop', 20, *words(200 + 30 * frame, 0, 0), *words(600, 0, 0), flight)
        call('addloop', 21, *words(-300, 100, 0), *words(0, 0, 0), flight)
        call('addloop', 23, *words(900, 0, 0), *words(-900, 0, 0), haste)
        call('addrealloop', 22, *words(0, 150, 0), *words(0, 0, 0), regen)
        call('entityposition', 0, *words(0, 0, 0))
        listen(0)
        call('startlocal', flight, 2)
        call('update')
    call('stoploop', 22)
    listen(0)
    call('clearloops', 1)
    listen(0)
    # Muted until the next registration.
    call('disable')
    call('start', 'none', 5, 1, one)
    call('beginregistration')
    clock(9500)
    call('start', 'none', 5, 1, one)
    call('update')
    return steps


def director_rows(trace):
    """Returns what T12.2 replays and compares, one row to a line with its tabs restored: each sound call (`call`),
    the client's time when it moved (`clock`, after the call it holds for), and the channels id's sound rules changed
    after the call (`director`)."""
    rows = [line.replace(b'\\x09', b'\t') for line in trace.split(b'\n')
            if line.startswith((b'call\tsound', b'clock\t', b'director\t'))]
    # The calls before the director started (mounting) have no rows of their own.
    first = next(index for index, row in enumerate(rows) if row.startswith(b'clock\t')) - 1
    rows = rows[first:]
    return b'\n'.join(rows) + b'\n'


def errors(trace):
    """The fatal rows of a trace, which mean id's client stopped."""
    return re.findall(rb'^fatal\t.*', trace, re.MULTILINE)
