#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Make the DEFLATE streams that the port's decompression is tested against (design doc test T2.4).

zlib writes them, so the port, which reads them with Apple's Compression framework, is checked against
another implementation. Together the streams use all three kinds of DEFLATE block.
"""
import base64
import zlib

# name, size in bytes, length of the repeating part, compression level, strategy
STREAMS = [
    ('one-byte', 1, 1, 9, zlib.Z_DEFAULT_STRATEGY),
    ('two-bytes', 2, 2, 9, zlib.Z_DEFAULT_STRATEGY),
    ('fixed-codes', 300, 300, 9, zlib.Z_FIXED),
    ('stored-block', 5000, 5000, 0, zlib.Z_DEFAULT_STRATEGY),
    ('dynamic-codes', 9000, 3000, 9, zlib.Z_DEFAULT_STRATEGY),
    ('codes-only', 2000, 700, 9, zlib.Z_HUFFMAN_ONLY),
    ('below-window', 32767, 1021, 6, zlib.Z_DEFAULT_STRATEGY),
    ('window', 32768, 1021, 6, zlib.Z_DEFAULT_STRATEGY),
    ('above-window', 32769, 1021, 6, zlib.Z_DEFAULT_STRATEGY),
    ('far-matches', 120000, 30000, 1, zlib.Z_DEFAULT_STRATEGY),
    ('below-64k', 65535, 1021, 1, zlib.Z_DEFAULT_STRATEGY),
    ('64k', 65536, 1021, 1, zlib.Z_DEFAULT_STRATEGY),
    ('one-megabyte', 1 << 20, 1021, 9, zlib.Z_DEFAULT_STRATEGY),
    ('eight-megabytes', 8 << 20, 4, 9, zlib.Z_DEFAULT_STRATEGY),
]


def contents(size, period):
    """Bytes 16 to 23 of id's generator (Q_rand: seed = 69069 * seed + 1) from seed 0, repeated."""
    seed, part = 0, bytearray()
    for _ in range(period):
        seed = (69069 * seed + 1) & 0xffffffff
        part.append(seed >> 16 & 0xff)
    return (bytes(part) * (size // period + 1))[:size]


def capture():
    """Returns the fixture: for each stream its name, size, period, CRC-32 and bytes in base 64."""
    rows = []
    for name, size, period, level, strategy in STREAMS:
        data = contents(size, period)
        compressor = zlib.compressobj(level, zlib.DEFLATED, -15, 8, strategy)
        stream = compressor.compress(data) + compressor.flush()
        rows.append('\t'.join([name, str(size), str(period), f'{zlib.crc32(data):08x}',
                               base64.b64encode(stream).decode()]))
    return ('\n'.join(rows) + '\n').encode()
