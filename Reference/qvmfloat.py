# SPDX-License-Identifier: GPL-2.0-or-later
"""Stages id's shared game files so that clang does their arithmetic the way the retail bytecode does.

id built `qagame.qvm` with its own lcc, whose target gives `double` the size of `float`. So in the bytecode every
operation on a `float` stays a `float`, where a C compiler would widen it to `double` because of a literal such as
`0.001`. lcc keeps each constant at full precision and folds constant expressions in double; a constant becomes a
`float` only where it goes into the bytecode. The game gets `sin`, `cos`, `atan2`, `sqrt`, `floor` and `ceil` from
the engine (`g_syscalls.asm`), which computes in double and returns a `float`.

A staged copy therefore has `f` on every floating literal, and its few constant expressions folded by hand. A
forced header makes the six engine functions take and return `float`. Python checks that no literal rounds
differently through double, so `0.001f` is the `float` lcc would have made from `0.001`.

Each file's global names get a prefix (`renames`), so the copy of `q_math.c` doesn't collide with the engine's.
"""
from fractions import Fraction
import re
import struct

GAME_FILES = ['game/bg_pmove.c', 'game/bg_slidemove.c', 'game/bg_misc.c', 'game/q_math.c']

# Constant expressions lcc folds in double. Each is replaced by the float it makes, written as a hex literal.
FOLDS = {
    'game/q_math.c': [('(M_PI*2 / 360)', 3.14159265358979323846 * 2 / 360),
                      ('(65536 / 360.0)', 65536 / 360.0)],
}

HEADER = '''/* SPDX-License-Identifier: GPL-2.0-or-later */
/* Made by qvmfloat.py: what the game's bytecode gets from the engine. */
#include <math.h>
#undef M_PI
#define M_PI 3.14159265358979323846f
#define sin( x ) ( (float)sin( (double)(float)( x ) ) )
#define cos( x ) ( (float)cos( (double)(float)( x ) ) )
#define sqrt( x ) ( (float)sqrt( (double)(float)( x ) ) )
#define atan2( y, x ) ( (float)atan2( (double)(float)( y ), (double)(float)( x ) ) )
#define floor( x ) ( (float)floor( (double)(float)( x ) ) )
#define ceil( x ) ( (float)ceil( (double)(float)( x ) ) )
#define fabs( x ) ( (float)fabs( (double)(float)( x ) ) )
'''

TOKEN = re.compile(r'''//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[A-Za-z_]\w*|0[xX][0-9a-fA-F]*\.?[0-9a-fA-F]*[pP][-+]?\d+[fFlL]?|(?:\d+\.\d*|\.\d+)(?:[eE][-+]?\d+)?[fFlL]?|\d+[eE][-+]?\d+[fFlL]?|0[xX][0-9a-fA-F]+[uUlL]*|\d+[uUlL]*|.''', re.S)


def as_float(value):
    """The nearest float to an exact value, as a Python float."""
    return struct.unpack('<f', struct.pack('<f', value))[0]


def hex_float(value):
    """A C literal for the float nearest a double."""
    return float.hex(as_float(value)) + 'f'


def float_neighbours(value):
    """The float below a float and the float above it."""
    bits = struct.unpack('<I', struct.pack('<f', value))[0]
    step = lambda delta: struct.unpack('<f', struct.pack('<I', bits + delta))[0]
    return (step(-1), step(1)) if value > 0 else (step(1), step(-1))


def check_literal(text):
    """Stops if a positive literal's nearest float isn't the float of its double, which is what lcc makes."""
    exact = Fraction(text.rstrip('fFlL'))
    through_double = as_float(float(exact))
    if exact == 0:
        return
    nearest = min((through_double, *float_neighbours(through_double)), key=lambda c: abs(Fraction(c) - exact))
    if nearest != through_double:
        raise SystemExit(f'qvmfloat: {text} rounds differently through double')


def floats(source, name):
    """A file's text with `f` on every floating literal, its constant expressions folded, outside text and comments."""
    for old, value in FOLDS.get(name, []):
        if source.count(old) < 1:
            raise SystemExit(f'qvmfloat: {name} has no "{old}"')
        source = source.replace(old, f'( {hex_float(value)} )')
    out = []
    for token in TOKEN.findall(source):
        if re.fullmatch(r'(?:\d+\.\d*|\.\d+)(?:[eE][-+]?\d+)?|\d+[eE][-+]?\d+', token):
            check_literal(token)
            token += 'f'
        out.append(token)
    staged = ''.join(out)
    for old, value in FOLDS.get(name, []):
        if staged.count(f'( {hex_float(value)} )') != source.count(f'( {hex_float(value)} )'):
            raise SystemExit(f'qvmfloat: {name} lost the folded "{old}"')
    return staged


def renames(symbols):
    """Compiler flags that give each global name of the staged files the prefix `Qvm_`."""
    return [f'-D{name}=Qvm_{name}' for name in sorted(symbols)]


# The part of the bytecode's own C library that the game reads and writes text with, and sorts with (bg_lib.c,
# built only for the bytecode). Each cut runs from a line found once in id's file up to the next line that starts what is dropped.
LIBRARY_FILE = 'game/bg_lib.c'
LIBRARY_CUTS = [("// bk001127 - needed for DLL's", '// this file is excluded from release builds'),
                ('static int randSeed = 0;', '// bk001127 - undid undo'),
                ('int atoi( const char *string ) {', 'int abs( int n ) {'),
                ('#define ALT', '/* this is really crappy */')]
LIBRARY_EDITS = [('#ifdef __LCC__\n\t\t\targ += 1;\t// everything is 32 bit in my compiler\n#else\n\t\t\targ += 2;\n#endif',
                  'arg += 1;'),
                 ('AddString( &buf_p, (char *)*arg, width, prec );', 'AddString( &buf_p, Sq3Text( *arg ), width, prec );')]
LIBRARY_NAMES = ['qsort', 'srand', 'rand', 'atof', '_atof', 'atoi', '_atoi', 'vsprintf']
LIBRARY_HEADER = '''/* Made by qvmfloat.py from id's bg_lib.c: the bytecode's own library, with lcc's 32-bit double. */
#include "q_shared.h"
#define double float
/* The text a word of vsprintf's arguments names (library.c). */
const char *Sq3Text( int index );
'''


def library(source):
    """The staged part of bg_lib.c: its qsort, random numbers, number reading and vsprintf, in single precision.

    vsprintf reads each argument as one 32-bit word, as lcc passes them, and a `%s` word is an index that
    `Sq3Text` turns into text. The functions are renamed `Lib_…` so that they don't hide the system's.
    """
    parts = []
    for first, stop in LIBRARY_CUTS:
        start = source.find(first)
        if source.count(first) != 1 or source.find(stop, start) < 0:
            raise SystemExit(f'qvmfloat: bg_lib.c has no single "{first}" followed by "{stop}"')
        parts.append(source[start:source.index(stop, start)])
    text = ''.join(parts)
    for old, new in LIBRARY_EDITS:
        if text.count(old) != 1:
            raise SystemExit(f'qvmfloat: bg_lib.c has no single "{old}"')
        text = text.replace(old, new)
    names = '|'.join(re.escape(name) for name in LIBRARY_NAMES)
    text = re.sub(rf'(?<![\w.])({names})(?=\s*\()', r'Lib_\1', text)
    return LIBRARY_HEADER + floats(text, LIBRARY_FILE)
