# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the small RoQ films and the script for the capture of id's film decoder (Reference/id/assets_roq.c).

The films are written here by hand, with nothing from the game's files: every kind of chunk id reads, every code of a
frame, motion with and without a mean and doubled for a wide film, mono and stereo sound, a packet, a whole 64 KB
chunk that overwrites id's first sound steps, a film without a codebook of its own, looping, holding, silence, and
films that end early or aren't films. The script carries each film in a `loose` step, so the trace holds everything
the Swift test needs. `retail_steps` are the steps for the owner's films, whose trace is summarised
(idcapture.capture_retail_films).
"""
import random
import struct
import zlib

import collision

SIGNATURE, INFO, CODEBOOK, VQ, JPEG, HANG, MONO, STEREO, PACKET = (
    0x1084, 0x1001, 0x1002, 0x1011, 0x1012, 0x1013, 0x1020, 0x1021, 0x1030)
# cl_cin.c's flags for CIN_PlayCinematic.
LOOP, HOLD, SILENT = 2, 4, 8


def chunk(kind, data=b'', argument=0):
    """A chunk: its identifier, the size of its data in four bytes, its argument, then the data."""
    return struct.pack('<HIH', kind, len(data), argument) + data


def header():
    """The file's header: id's identifier, a size id doesn't read, and 30 frames a second."""
    return struct.pack('<HIH', SIGNATURE, 0xFFFFFFFF, 30)


def information(width, height):
    """The frame's size, and the largest and smallest blocks."""
    return chunk(INFO, struct.pack('<4H', width, height, 8, 4))


def codebook(rng, two, four):
    """A codebook of `two` 2×2 cells and `four` 4×4 cells of random colours (0 for both means 256 of each)."""
    count2 = two or 256
    count4 = four if two else 256
    data = bytes(rng.randrange(256) for _ in range(count2 * 6))
    data += bytes(rng.randrange(count2) for _ in range(count4 * 4))
    return chunk(CODEBOOK, data, (two << 8 | four) if two else 0)


class Codes:
    """Writes a frame's codes as id reads them: 16-bit words of eight 2-bit codes, each before the bytes after it."""

    def __init__(self):
        self.data = bytearray()
        self.slot = 0
        self.count = 8

    def code(self, value):
        if self.count == 8:
            self.slot = len(self.data)
            self.data += b'\0\0'
            self.count = 0
        word = struct.unpack_from('<H', self.data, self.slot)[0] | value << (14 - 2 * self.count)
        struct.pack_into('<H', self.data, self.slot, word)
        self.count += 1

    def byte(self, value):
        self.data.append(value)


def motion(rng, x, y, size, width, height, mean, wide):
    """A motion code that moves a block from inside the other frame, or None when no code does."""
    step = 2 if wide else 1
    choices = []
    for code in range(256):
        dx = (code >> 4) + mean[0] - 8
        dy = (code & 15) + mean[1] - 8
        left, top = x - dx * step, y - dy * step
        if 0 <= left and left + size <= width and 0 <= top and top + size <= height:
            choices.append(code)
    return rng.choice(choices) if choices else None


def frame(rng, width, height, mean=(0, 0), cells=(256, 256), wide=False):
    """A frame of random codes over every 8×8 cell, in id's order (setupQuad), with its motion's mean."""
    codes = Codes()
    for block_y in range(0, height, 16):
        for block_x in range(0, width, 16):
            for x, y in ((block_x, block_y), (block_x + 8, block_y), (block_x, block_y + 8),
                         (block_x + 8, block_y + 8)):
                kind = rng.choice((0, 1, 2, 3))
                move = motion(rng, x, y, 8, width, height, mean, wide)
                if kind == 1 and move is None:
                    kind = 2
                codes.code(kind)
                if kind == 1:
                    codes.byte(move)
                elif kind == 2:
                    codes.byte(rng.randrange(cells[1]))
                elif kind == 3:
                    for small_x, small_y in ((x, y), (x + 4, y), (x, y + 4), (x + 4, y + 4)):
                        small = rng.choice((0, 1, 2, 3))
                        move = motion(rng, small_x, small_y, 4, width, height, mean, wide)
                        if small == 1 and move is None:
                            small = 2
                        codes.code(small)
                        if small == 1:
                            codes.byte(move)
                        elif small == 2:
                            codes.byte(rng.randrange(cells[1]))
                        elif small == 3:
                            for _ in range(4):
                                codes.byte(rng.randrange(cells[0]))
    argument = (mean[0] & 0xFF) << 8 | (mean[1] & 0xFF)
    return chunk(VQ, bytes(codes.data), argument)


def sound(rng, kind, size, argument):
    """A sound chunk of random steps."""
    return chunk(kind, bytes(rng.randrange(256) for _ in range(size)), argument)


# Every film ends with an empty chunk: id never decodes a film's last chunk, because its count of what was read
# reaches the file's size first.
END = chunk(JPEG)


def films():
    """The films, by name."""
    rng = random.Random(1999)
    made = {}
    # A 32×32 film with everything a frame can do.
    synth = header() + information(32, 32) + codebook(rng, 16, 8) + frame(rng, 32, 32, cells=(16, 8))
    synth += sound(rng, MONO, 50, 0x1234) + frame(rng, 32, 32, cells=(16, 8))
    packet = codebook(rng, 0, 0) + frame(rng, 32, 32, mean=(3, -2)) + sound(rng, STEREO, 101, 0x80F0)
    synth += chunk(PACKET, packet, 3) + chunk(HANG) + frame(rng, 32, 32, mean=(-5, 4))
    # A whole chunk: the next header, read with it, lands on id's first four sound steps, which the sound then uses.
    synth += chunk(JPEG, b'J' * 65536) + chunk(MONO, bytes([0, 1, 2, 3, 3, 2, 1, 0, 200, 4]), 0x0100)
    synth += frame(rng, 32, 32, mean=(7, 7)) + frame(rng, 32, 32) + END
    made['synth'] = synth
    # The first frame of a 64×16 film moves in steps of two, and has no codebook: it draws the last film's.
    made['wide'] = (header() + information(64, 16) + frame(rng, 64, 16, wide=True)
                    + frame(rng, 64, 16, mean=(2, 1), wide=True) + frame(rng, 64, 16, mean=(-1, 0), wide=True) + END)
    # Stereo before the frame's size: the sound starts again from the mixer's time.
    made['stereo'] = (header() + sound(rng, STEREO, 8, 0x1020) + information(16, 16) + codebook(rng, 4, 2)
                      + frame(rng, 16, 16, cells=(4, 2)) + sound(rng, MONO, 21, 0xFFFF) + sound(rng, STEREO, 64, 0)
                      + frame(rng, 16, 16, cells=(4, 2)) + END)
    # Short, for looping and holding.
    made['short'] = (header() + information(16, 16) + codebook(rng, 8, 4) + frame(rng, 16, 16, cells=(8, 4))
                     + frame(rng, 16, 16, cells=(8, 4)) + END)
    # Endings: an unknown chunk, a chunk too big, id's identifier where a chunk's should be, and a file cut short.
    made['unknown'] = header() + information(16, 16) + chunk(0x1050, b'xyz') + END
    made['big'] = header() + information(16, 16) + struct.pack('<HIH', VQ, 65537, 0) + END
    made['again'] = (header() + information(16, 16) + codebook(rng, 4, 4) + frame(rng, 16, 16, cells=(4, 4))
                     + header() + END)
    made['cut'] = synth[:len(synth) - 100]
    made['bad'] = struct.pack('<HIH', 0x1085, 0, 30) + END
    return made


def script():
    """The text of the capture script."""
    made = films()
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'loose\tdata/baseq3/default.cfg\t=unbindall\\x0a']
    steps += [f'loose\tdata/baseq3/video/{name}.roq\t={collision.escaped(data)}' for name, data in made.items()]
    steps += ['mount', 'film\tsynth.roq\t0', 'film\twide.roq\t0', 'film\tstereo.roq\t0', 'film\tsynth.roq\t8',
              'film\tvideo/short.roq\t2\t12', 'film\tshort.roq\t4', 'film\tshort.roq\t6\t12',
              'film\tunknown.roq\t0', 'film\tbig.roq\t0', 'film\tagain.roq\t0', 'film\tagain.roq\t2\t10',
              'film\tcut.roq\t0', 'film\tbad.roq\t0', 'film\tmissing.roq\t0']
    return '\n'.join(steps + handle_steps()) + '\n'


def handle_steps():
    """Films played as the modules and the console play them: on a clock, two at once, drawn and uploaded."""
    # bad.roq kept its slot: RoQShutdown leaves a film that never started. Closing every film frees it.
    steps = ['filmclock\t1000\t7', 'cinema', 'closeall']
    # A looping film in a corner, run, drawn and uploaded as the menus do.
    steps += ['cinplay\tshort.roq\t10\t20\t300\t200\t2', 'cinplay\tshort.roq\t0\t0\t1\t1\t0']
    for _ in range(14):
        steps += ['cinrun\t0', 'cindraw\t0', 'cinupload\t0']
    # A second film: running either starts it again, because they share their frames.
    steps += ['cinplay\tsynth.roq\t0\t0\t64\t64\t8', 'cinrun\t1', 'cinrun\t1', 'cinrun\t0', 'cinrun\t1',
              'cindraw\t1', 'cinextents\t1\t100\t100\t32\t32', 'video\t1280\t960', 'cindraw\t1', 'cindraw\t1',
              'video\t640\t480']
    # Without in-game video a surface's film stops after its first frame.
    steps += ['force\tr_inGameVideo\t0', 'cinplay\twide.roq\t0\t0\t256\t256\t26']
    for _ in range(5):
        steps += ['cinrun\t2', 'cinupload\t2']
    # A surface's clock skips the time it wasn't drawn.
    steps += ['force\tr_inGameVideo\t1', 'cinplay\tstereo.roq\t0\t0\t256\t256\t26', 'cinrun\t3', 'cinrun\t3',
              'filmclock\t9000\t7', 'cinrun\t3', 'cinupload\t3', 'cinrun\t3', 'filmclock\t9500\t40', 'cinrun\t3']
    steps += ['cinstop\t1', 'cinstop\t1', 'cinrun\t1', 'cindraw\t1', 'closeall']
    # Holding at the end.
    steps += ['cinplay\tshort.roq\t0\t0\t640\t480\t4'] + ['cinrun\t0'] * 10 + ['cindraw\t0', 'cinstop\t0']
    # The console's films: the logo, then what `nextmap` names.
    steps += ['filmclock\t20000\t5', 'force\tnextmap\tcinematic stereo.roq', 'now\tcinematic short.roq', 'cinema']
    steps += ['screenrun', 'screendraw'] * 8 + ['run', 'cinema'] + ['screenrun'] * 10
    steps += ['cinema', 'now\tcinematic short.roq 2', 'cinema'] + ['screenrun'] * 12
    steps += ['now\tcinematic short.roq 1', 'cinema', 'cinrun\t0', 'screenstop', 'now\tcinematic demoend.roq', 'cinema']
    steps += ['now\tcinematic again.roq', 'cinema', 'cinplay\tsynth.roq\t0\t0\t64\t64\t0', 'screenstop',
              'closeall']
    return steps


def retail_steps(names):
    """The steps for the owner's films: each decoded once, from its start to its end."""
    return ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount'] + [f'film\t{name}\t0' for name in names]


def retail_summary(trace):
    """The pinned summary of the retail films: for each, in name order, the number of frames and sound chunks id
    decoded, and the size and CRC-32 of its step and rows without what id printed. The names stay out."""
    rows = []
    for block in trace.split(b'\n> ')[1:]:
        step, *lines = block.splitlines()
        if not step.startswith(b'film\t'):
            continue
        kept = [line for line in lines if not line.startswith(b'print\t')]
        text = step + b'\n' + b''.join(line + b'\n' for line in kept)
        frames = sum(line.startswith(b'frame\t') for line in kept)
        sounds = sum(line.startswith(b'sound\t') for line in kept)
        rows.append(f'film\t{len(rows)}\t{frames}\t{sounds}\t{len(text)}\t{zlib.crc32(text):08x}'.encode())
    return b'\n'.join(rows) + b'\n'
