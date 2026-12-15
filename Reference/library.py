# SPDX-License-Identifier: GPL-2.0-or-later
"""The capture script for the bytecode's own C library (bg_lib.c), which id/library.c runs.

Each step gives id's staged functions an input the game module meets: the numbers in a level's entity text, the
seeds the server gives, and the formats the game prints with. The inputs include what a C library would read
otherwise: bytes from 0x80 up, which the bytecode's signed `char` skips as white space, a number that starts with
its point, an exponent, which isn't read, and a sum past 32 bits.
"""
import struct

from collision import escaped

INTEGERS = ['', '  42', '-17', '+8x', '\x80 5', '2147483648', '-2147483649', '12.7', 'abc', '\t-0', '0099', '- 3']
FLOATS = ['0', '0.1', '1.5', '-3.25', '.5', '-.75', '+2.', '123456789', '1e5', '\xff 7.125', '0.333333333',
          '640', '-0', '3.14159265358979', '0.000001', '99999.99999', 'x1']
FLOAT_SCANS = ['1 2 3', '-64 128.5 -0.25', '1,2,3', '.5 1 2', '  10', '', '0 0 1e3', '-1024 512.125 \x80-16']
INTEGER_SCANS = ['4 5', '-1 x', '', '7\t-8 9']
SEEDS = [0, 1, 12345, 1000000, 4294967295]
# Lists for qsort: every length its insertion sort takes (under 7), its single median (7), its median of three (8 to
# 40) and its median of medians (over 40), with repeats, so that ties and the comparison's disorder both arise.
SORT_LENGTHS = [0, 1, 2, 3, 5, 6, 7, 8, 9, 12, 20, 33, 40, 41, 48, 63, 64]


def bits(value):
    """A float's bits in hexadecimal, as a `format` argument writes it."""
    return 'f' + struct.pack('>f', value).hex()


FORMATS = [
    ('%i', 'i0'), ('%i', 'i-2147483647'), ('%d%%', 'i7'), ('%5i|%-5i|%05i|%-05i', 'i-42', 'i-42', 'i-42', 'i-42'),
    ('%c%c', 'i65', 'i2048'), ('%s/%5s/%-5s/%.2s', 'sab', 'sab', 'sab', 'sabc'), ('[%s]', 'n'), ('[%.1s]', 'n'),
    ('%f', bits(0)), ('%f', bits(1.5)), ('%f', bits(-0.1)), ('%f', bits(123.456)), ('%f', bits(1048576.5)),
    ('%.2f', bits(2.999)), ('%8.3f|', bits(-7.0625)), ('%.0f', bits(9.9)), ('%x|%u', 'i97', 'i98'),
    ('%3i:%i%i ', 'i5', 'i0', 'i7'), ('%-20s %i', 'sgamename', 'i3'), ('%5.1f', bits(-0.05)), ('%f', 'i1'),
    ('%i', bits(1.0)), ('no specifiers', ), ('%s %s', 'sa', 'sb'), ('%10.4f', bits(3.14159)),
]


def sort_lists():
    """The lists to sort: numbers below 100 from a fixed linear congruential sequence, so the script never
    changes."""
    seed = 7
    lists = []
    for length in SORT_LENGTHS:
        values = []
        for _ in range(length):
            seed = (seed * 1103515245 + 12345) % 2**31
            values.append(seed // 65536 % 100)
        lists.append(values)
    lists.append([3] * 12)
    lists.append(list(range(50, 0, -1)))
    lists.append([value % 7 * 10 + 1 for value in range(45)])
    return lists


def script():
    """The text of the capture script."""
    steps = [f'rand\t{seed}\t40' for seed in SEEDS]
    steps += [f'atoi\t{escaped(text.encode("latin-1"))}' for text in INTEGERS]
    steps += [f'atof\t{escaped(text.encode("latin-1"))}' for text in FLOATS]
    steps += [f'scanf\t3\t{escaped(text.encode("latin-1"))}' for text in FLOAT_SCANS]
    steps += [f'scani\t2\t{escaped(text.encode("latin-1"))}' for text in INTEGER_SCANS]
    steps += ['sort\t' + ','.join(str(value) for value in values) for values in sort_lists()]
    steps += ['format\t' + '\t'.join(escaped(field.encode('latin-1')) for field in fields) for fields in FORMATS]
    return '\n'.join(steps) + '\n'
