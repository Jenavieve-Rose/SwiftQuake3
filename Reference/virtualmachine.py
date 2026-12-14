# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the QVM programs and the script of the virtual machine capture.

Three programs, the same on every run, none with anything of the game in it:

    operations.qvm  one procedure for each instruction, called with every pair of a table of awkward values
    sequences.qvm   10,000 procedures, each a different random sequence of instructions
    faults.qvm      what a program must not do; id's release build has no checks, so only the port runs it

    virtualmachine.py <folder>   writes the three into a folder, for `q3tool vm translate`
"""
from pathlib import Path
import struct
import sys

NAMES = ('UNDEF IGNORE BREAK ENTER LEAVE CALL PUSH POP CONST LOCAL JUMP EQ NE LTI LEI GTI GEI LTU LEU GTU GEU EQF NEF '
         'LTF LEF GTF GEF LOAD1 LOAD2 LOAD4 STORE1 STORE2 STORE4 ARG BLOCK_COPY SEX8 SEX16 NEGI ADD SUB DIVI DIVU MODI '
         'MODU MULI MULU BAND BOR BXOR BCOM LSH RSHI RSHU NEGF ADDF SUBF DIVF MULF CVIF CVFI').split()
CODES = {name: code for code, name in enumerate(NAMES)}
BRANCHES = NAMES[CODES['EQ']:CODES['GEF'] + 1]
WIDE = {'ENTER', 'LEAVE', 'CONST', 'LOCAL', 'BLOCK_COPY', *BRANCHES}
SEQUENCES = 10000
# The first entries of the table of procedures in sequences.qvm, which the sequences call.
HELPERS = 3


def bits(value):
    """The bits of a float, as a signed number."""
    return struct.unpack('<i', struct.pack('<f', value))[0]


VALUES = [0, 1, -1, 2, 3, 7, 31, 33, 127, 128, 255, 32768, 65535, 0x12345678, 0x7fffffff, -0x80000000,
          bits(0.5), bits(-1.5), bits(3.99), bits(-1e6), bits(1e-40), bits(3e9), bits(float('inf'))]


class Program:
    """An assembler: instructions with labels, and words of data."""

    def __init__(self):
        self.code, self.labels, self.data = [], {}, [0]

    def label(self, name):
        self.labels[name] = len(self.code)

    def add(self, name, operand=None):
        self.code.append((name, operand))

    def words(self, *values):
        """Adds words of data, or names of labels for their instruction numbers, and returns their address."""
        address = len(self.data) * 4
        self.data += values
        return address

    def resolve(self, value):
        return self.labels[value] if isinstance(value, str) else value

    def file(self, size):
        """The program as a .qvm whose memory has `size` bytes, half of the data in the segment for literals."""
        code = b''
        for name, operand in self.code:
            code += bytes([CODES[name]])
            if name in WIDE:
                code += struct.pack('<I', self.resolve(operand) & 0xffffffff)
            elif name == 'ARG':
                code += bytes([operand])
        data = b''.join(struct.pack('<I', self.resolve(word) & 0xffffffff) for word in self.data)
        padding = -len(code) % 4
        literals = len(data) // 8 * 4
        header = struct.pack('<8i', 0x12721444, len(self.code), 32, len(code), 32 + len(code) + padding,
                             len(data) - literals, literals, size - len(data))
        return header + code + bytes(padding) + data


def add_dispatcher(program, table):
    """vmMain(index, a, b): calls the procedure at `index` of a table with the other two arguments."""
    program.add('ENTER', 24)
    for index in (1, 2):
        program.add('LOCAL', 24 + 8 + 4 * index)
        program.add('LOAD4')
        program.add('ARG', 4 + 4 * index)
    program.add('LOCAL', 24 + 8)
    program.add('LOAD4')
    program.add('CONST', 2)
    program.add('LSH')
    program.add('CONST', table)
    program.add('ADD')
    program.add('LOAD4')
    program.add('CALL')
    program.add('LEAVE', 24)


def operations():
    """operations.qvm: vmMain(kind, i, j) runs an instruction on two of VALUES."""
    program = Program()
    values = program.words(*VALUES)
    scratch = program.words(*range(0x01020304, 0x01020304 + 32 * 0x01010101, 0x01010101))
    kinds = [name for name in NAMES if name not in ('ENTER', 'LEAVE', 'CALL', 'CONST', 'LOCAL', 'UNDEF', 'IGNORE')]
    kinds += ['UNDEF', 'IGNORE', 'CALL']
    table = program.words(*(f'kind {name}' for name in kinds))
    add_dispatcher(program, table)

    def argument(index):
        """Pushes a value: the argument is its place in the table."""
        program.add('LOCAL', 16 + 8 + 4 * index)
        program.add('LOAD4')
        program.add('CONST', 4)
        program.add('MULI')
        program.add('CONST', values)
        program.add('ADD')
        program.add('LOAD4')

    def scratch_address(mask):
        argument(0)
        program.add('CONST', mask)
        program.add('BAND')
        program.add('CONST', scratch)
        program.add('ADD')

    for name in kinds:
        program.label(f'kind {name}')
        program.add('ENTER', 16)
        if name in ('BREAK', 'UNDEF', 'IGNORE'):
            argument(0)
            program.add(name)
        elif name == 'PUSH':
            program.add(name)
        elif name == 'POP':
            argument(0)
            argument(1)
            program.add(name)
        elif name == 'JUMP':
            for target, value in (('taken', 1), ('not taken', 2)):
                program.add('CONST', f'{target} {name}')
                program.add(name)
                program.label(f'{target} {name}')
                program.add('CONST', value)
                if value == 1:
                    program.add('POP')
        elif name in BRANCHES:
            argument(0)
            argument(1)
            program.add(name, f'taken {name}')
            program.add('CONST', 0)
            program.add('LEAVE', 16)
            program.label(f'taken {name}')
            program.add('CONST', 1)
        elif name.startswith('LOAD'):
            argument(0)
            program.add(name)
        elif name.startswith('STORE'):
            scratch_address(63)
            argument(1)
            program.add(name)
            scratch_address(60)
            program.add('LOAD4')
        elif name == 'BLOCK_COPY':
            scratch_address(60)
            program.add('CONST', scratch + 16)
            program.add(name, 24)
            scratch_address(60)
            program.add('LOAD4')
        elif name == 'ARG':
            argument(1)
            program.add(name, 8)
            program.add('LOCAL', 8)
            program.add('LOAD4')
        elif name == 'CALL':
            argument(0)
            program.add('ARG', 8)
            argument(1)
            program.add('ARG', 12)
            program.add('CONST', -1)
            program.add('CALL')
        elif name in ('SEX8', 'SEX16', 'NEGI', 'BCOM', 'NEGF', 'CVIF', 'CVFI'):
            argument(0)
            program.add(name)
        else:
            if name in ('DIVI', 'DIVU', 'MODI', 'MODU'):
                # Dividing by zero is for faults.qvm.
                argument(1)
                program.add('CONST', 0)
                program.add('NE', f'divide {name}')
                program.add('CONST', 0x5a5a)
                program.add('LEAVE', 16)
                program.label(f'divide {name}')
            argument(0)
            argument(1)
            program.add(name)
        program.add('LEAVE', 16)
    return program.file(1 << 18), kinds


class Sequence:
    """One random procedure. It tracks what is on the operand stack, so that every path agrees on it."""

    FRAME = 8 + 12 + 24

    def __init__(self, program, number, random, scratch):
        self.program, self.number, self.random, self.scratch = program, number, random, scratch
        self.kinds, self.names, self.loops = [], 0, 0

    def push(self, kind):
        self.kinds.append(kind)

    def new_label(self):
        self.names += 1
        return f'sequence {self.number} {self.names}'

    def local(self):
        return 20 + 4 * self.random.below(4)

    def value(self):
        """Pushes one value."""
        add, below = self.program.add, self.random.below
        choice = below(7)
        kind = 'integer'
        if choice == 0:
            add('CONST', VALUES[below(16)])
        elif choice == 1:
            add('CONST', self.random.next() - (1 << 31))
        elif choice == 2:
            add('CONST', bits((below(4001) - 2000) / 8))
            kind = 'float'
        elif choice == 3:
            add('LOCAL', self.local())
            add('LOAD4')
        elif choice == 4:
            add('LOCAL', self.FRAME + 8 + 4 + 4 * below(2))
            add('LOAD4')
        elif choice == 5:
            add('CONST', self.scratch + below(256))
            add(('LOAD1', 'LOAD2', 'LOAD4')[below(3)])
        else:
            add('LOCAL', self.local())
        self.push(kind)

    def operate(self):
        """Replaces the top one or two values by what an instruction makes of them."""
        add, below = self.program.add, self.random.below
        kind = self.kinds.pop()
        if kind == 'float':
            if self.kinds and self.kinds[-1] == 'float' and below(3):
                add(('ADDF', 'SUBF', 'MULF', 'DIVF')[below(4)])
                return
            name = ('NEGF', 'CVFI')[below(2)]
            add(name)
            self.push('float' if name == 'NEGF' else 'integer')
        elif self.kinds and below(3):
            add(('ADD', 'SUB', 'MULI', 'MULU', 'BAND', 'BOR', 'BXOR', 'LSH', 'RSHI', 'RSHU')[below(10)])
            self.kinds[-1] = 'integer'
        elif below(4) == 0:
            add('CONST', VALUES[1 + below(15)])
            add(('DIVI', 'DIVU', 'MODI', 'MODU')[below(4)])
            self.push('integer')
        else:
            name = ('SEX8', 'SEX16', 'NEGI', 'BCOM', 'CVIF', 'LOAD1', 'LOAD2', 'LOAD4')[below(8)]
            add(name)
            self.push('float' if name == 'CVIF' else 'integer')

    def store(self):
        add, below = self.program.add, self.random.below
        if below(2):
            add('LOCAL', self.local())
            self.push('integer')
            self.value()
            add('STORE4')
        else:
            add('CONST', self.scratch + below(256))
            self.push('integer')
            self.value()
            add(('STORE1', 'STORE2', 'STORE4')[below(3)])
        del self.kinds[-2:]

    def copy(self):
        for _ in range(2):
            self.program.add('CONST', self.scratch + 4 * self.random.below(48))
        self.program.add('BLOCK_COPY', 4 * self.random.below(16))

    def call(self):
        """Calls a helper, or the host: to mix two numbers, to write to memory, or to call back in."""
        add, below = self.program.add, self.random.below
        choice = below(4)
        if choice == 2:
            add('CONST', self.scratch + 4 * below(64))
        elif choice == 3:
            add('CONST', below(HELPERS))
        else:
            self.value()
            self.kinds.pop()
        add('ARG', 8)
        for offset in (12, 16):
            self.value()
            self.kinds.pop()
            add('ARG', offset)
        add('CONST', f'helper {below(HELPERS)}' if choice == 0 else -choice)
        add('CALL')
        self.push('integer')

    def branch(self):
        """Skips a statement when a comparison of the top two values holds."""
        self.value()
        if len(self.kinds) < 2:
            self.value()
        del self.kinds[-2:]
        target = self.new_label()
        self.program.add(BRANCHES[self.random.below(16)], target)
        self.statement()
        self.program.label(target)

    def loop(self):
        add, counter = self.program.add, 36
        self.loops += 1
        add('LOCAL', counter)
        add('CONST', 1 + self.random.below(4))
        add('STORE4')
        start = self.new_label()
        self.program.label(start)
        self.statement()
        for name, operand in (('LOCAL', counter), ('LOCAL', counter), ('LOAD4', None), ('CONST', -1), ('ADD', None),
                              ('STORE4', None), ('LOCAL', counter), ('LOAD4', None), ('CONST', 0), ('GTI', start)):
            add(name, operand)

    def choose(self):
        """A C `switch`: a jump through a table."""
        add = self.program.add
        cases = [self.new_label() for _ in range(4)]
        end = self.new_label()
        table = self.program.words(*cases)
        add('LOCAL', self.FRAME + 12)
        add('LOAD4')
        for name, operand in (('CONST', 3), ('BAND', None), ('CONST', 2), ('LSH', None), ('CONST', table), ('ADD', None),
                              ('LOAD4', None), ('JUMP', None)):
            add(name, operand)
        for case in cases:
            self.program.label(case)
            self.store()
            add('CONST', end)
            add('JUMP')
        self.program.label(end)

    def statement(self):
        """Something that leaves the stack as it was."""
        choice = self.random.below(5)
        if choice < 3:
            self.store()
        elif choice == 3:
            self.copy()
        else:
            self.program.add('PUSH')
            self.program.add('POP')

    def write(self):
        random, add = self.random, self.program.add
        self.program.label(f'sequence {self.number}')
        add('ENTER', self.FRAME)
        for _ in range(2 + random.below(5)):
            choice = random.below(24)
            if choice < 8 or not self.kinds:
                self.value()
            elif choice < 17:
                self.operate()
            elif choice < 19:
                self.statement()
            elif choice == 19:
                self.call()
            elif choice == 20:
                self.branch()
            elif choice == 21 and not self.loops:
                self.loop()
            elif choice == 22 and random.below(4) == 0:
                self.choose()
            else:
                add('BREAK')
        if random.below(16) == 0:
            for _ in self.kinds:
                add('POP')
            add('PUSH')
        else:
            while len(self.kinds) > 1:
                self.kinds.pop()
                add(('BXOR', 'ADD', 'SUB')[random.below(3)])
            if not self.kinds:
                self.value()
        add('LEAVE', self.FRAME)


class Random:
    """A small generator of its own, so that Python's can change."""

    def __init__(self, seed):
        self.state = seed

    def next(self):
        """32 bits."""
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) % (1 << 64)
        return self.state >> 32

    def below(self, limit):
        return self.next() % limit


def sequences():
    """sequences.qvm: vmMain(index, a, b) runs a helper or, from HELPERS on, a sequence."""
    program, random = Program(), Random(5)
    scratch = program.words(*(random.next() for _ in range(80)))
    table = program.words(*(f'helper {index}' for index in range(HELPERS)),
                          *(f'sequence {index}' for index in range(SEQUENCES)))
    add_dispatcher(program, table)
    first, second = 8 + 12, 8 + 16
    for index, body in enumerate((
            [('LOCAL', first), ('LOAD4', None), ('LOCAL', second), ('LOAD4', None), ('SUB', None)],
            [('LOCAL', first), ('LOAD4', None), ('LOCAL', second), ('LOAD4', None), ('BXOR', None), ('CVIF', None)],
            # Nothing returned: the caller gets what the stack had there.
            [('CONST', scratch), ('LOCAL', first), ('LOAD4', None), ('STORE1', None), ('PUSH', None)])):
        program.label(f'helper {index}')
        program.add('ENTER', 8)
        for name, operand in body:
            program.add(name, operand + 4 if name == 'LOCAL' else operand)
        program.add('LEAVE', 8)
    for number in range(SEQUENCES):
        Sequence(program, number, random, scratch).write()
    return program.file(1 << 19)


FAULTS = ['jump outside', 'jump negative', 'call outside', 'recursion', 'unknown system call', 'division', 'remainder',
          'unsigned division', 'unsigned remainder', 'misaligned copy', 'runaway', 'deep stack', 'return address',
          'outside string']


def faults():
    """faults.qvm: vmMain(index, a, b) does something that a program must not do."""
    program = Program()
    table = program.words(*FAULTS)
    add_dispatcher(program, table)
    bodies = {
        'jump outside': [('CONST', 1 << 20), ('JUMP', None)],
        'jump negative': [('CONST', -5), ('JUMP', None)],
        'call outside': [('CONST', 1 << 20), ('CALL', None)],
        'recursion': [('CONST', 'recursion'), ('CALL', None)],
        'unknown system call': [('CONST', -1000), ('CALL', None)],
        'division': [('CONST', 1), ('CONST', 0), ('DIVI', None)],
        'remainder': [('CONST', 1), ('CONST', 0), ('MODI', None)],
        'unsigned division': [('CONST', 1), ('CONST', 0), ('DIVU', None)],
        'unsigned remainder': [('CONST', 1), ('CONST', 0), ('MODU', None)],
        'misaligned copy': [('CONST', 64), ('CONST', 130), ('BLOCK_COPY', 8), ('CONST', 0)],
        'runaway': [('CONST', 'runaway loop'), ('JUMP', None)],
        'deep stack': [('CONST', 1), ('CONST', 'deep stack'), ('CALL', None), ('ADD', None)],
        # The procedure's own return address becomes -2.
        'return address': [('LOCAL', 16), ('CONST', -2), ('STORE4', None), ('CONST', 7)],
        'outside string': [('CONST', -8), ('ARG', 8), ('CONST', 1 << 20), ('ARG', 12), ('CONST', -4), ('CALL', None)],
    }
    for name, body in bodies.items():
        program.label(name)
        program.add('ENTER', 16)
        if name == 'runaway':
            program.label('runaway loop')
        for instruction in body:
            program.add(*instruction)
        program.add('LEAVE', 16)
    return program.file(1 << 18)


def programs():
    """{file name: contents} of the three programs."""
    return {'operations.qvm': operations()[0], 'sequences.qvm': sequences(), 'faults.qvm': faults()}


def script():
    """The steps of the capture; the programs are in the folder it runs in."""
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'loose\tdata/baseq3/vm/magic.qvm\t=' + 'x' * 40,
             'loose\tdata/baseq3/vm/code.qvm\t=' + ''.join(
                 f'\\x{byte:02x}' for byte in struct.pack('<8i', 0x12721444, 0, 32, 0, 32, 0, 0, 0)),
             'mount', 'vmload\tmissing', 'vmload\tmagic', 'vmload\tcode', 'vmload\toperations']
    steps += [f'operations\t{index}\t{len(VALUES)}\t{name}' for index, name in enumerate(operations()[1])]
    steps += ['image', 'vmrestart', 'image', 'vmload\tsequences', 'vminfo']
    for first in range(0, SEQUENCES, 500):
        steps += [f'sequences\t{HELPERS + first}\t500', 'image']
    return '\n'.join(steps) + '\n'


def retail_steps():
    """Calls into the three retail modules, with a host that answers every system call with zero."""
    modules = {
        # UI_GETAPIVERSION, then UI_INIT, then a key, the mouse and two frames of the menu.
        'ui': (0, [(0, 0, 0), (1, 0, 0), (7, 1, 0), (5, 1000, 0), (3, 133, 1), (4, 40, 30), (5, 1100, 0), (2, 0, 0)]),
        # GAME_INIT, which ends in an error because there is no map; then frames of the game it left.
        'qagame': (1, [(0, 1000, 5), *((8, time, 0) for time in range(1100, 3000, 100)), (9, 0, 0), (10, 3000, 0),
                       (1, 0, 0)]),
        # CG_INIT, which ends in an error because the host's game has no version; then what works without it.
        'cgame': (1, [(0, 0, 0), (3, 1000, 0), (4, 0, 0), (2, 0, 0), (5, 0, 0), (6, 133, 1), (7, 10, 10), (1, 0, 0)]),
    }
    steps = []
    for name, (error, calls) in modules.items():
        steps += [f'vmretail\t{name}\t{error}', 'image']
        for command, first, second in calls:
            steps += [f'vmcall\t{command}\t{first}\t{second}', 'image']
    return steps


def write(folder):
    for name, contents in programs().items():
        (folder / name).write_bytes(contents)


if __name__ == '__main__':
    write(Path(sys.argv[1]))
