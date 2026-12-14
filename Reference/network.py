# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the script for the capture of id's network code (idcapture.py): messages, states, channels and packets.

Every value is made here, the same on every run, with nothing from the game's files.
"""
import struct

ENTITY_WORDS, PLAYER_WORDS = 52, 117
# The words that hold floats, in the order of id's structures (q_shared.h).
ENTITY_FLOATS = {*range(6, 12), *range(15, 21), *range(23, 35)}
PLAYER_FLOATS = {*range(5, 11), *range(23, 26), *range(38, 41)}
FLOATS = [1.0, -1.0, 0.5, -0.0, 4095.0, 4096.0, -4096.0, -4097.0, 123.25, -700.0, 1e9, 2147483648.0, float('inf')]
NOT_A_NUMBER = 0x7fc00001
INTEGERS = [1, 2, 127, 128, 255, 256, 1023, 1024, 32767, 32768, 65535, 65536, 0x7fffffff, 0x80000000, 0xffffffff]


class Values:
    """A generator of numbers that is the same in every version of Python."""

    def __init__(self, seed):
        self.state = seed

    def below(self, limit):
        self.state = (self.state * 1103515245 + 12345) & 0x7fffffff
        return (self.state >> 8) % limit

    def word(self):
        return self.below(65536) << 16 | self.below(65536)

    def choose(self, options):
        return options[self.below(len(options))]


def float_word(value):
    return struct.unpack('<I', struct.pack('<f', value))[0]


def state_value(values, is_float):
    kind = values.below(4)
    if is_float:
        return (float_word(values.choose(FLOATS)) if kind == 0 else float_word(values.below(8192) - 4096.0) if kind < 3
                else float_word(values.below(80000) / 7 - 4000))
    return values.choose(INTEGERS) if kind == 0 else values.word() >> (8 * kind)


def words(state):
    return ' '.join(f'{index}={word:x}' for index, word in sorted(state.items()) if word)


def state_steps(verb, count, floats, values):
    """Each field alone, then states where many differ."""
    def line(before, after):
        if verb == 'player':
            return f'player\t{words(before)}\t{words(after)}'
        return f'entity\t0\t0\t{words(before)}\t{words({**after, 0: values.below(1023)})}'

    yield line({}, {})
    for index in range(1 if verb == 'entity' else 0, count):
        yield line({}, {index: float_word(-5.0) if index in floats else 1})
        yield line({index: float_word(2.5) if index in floats else 3}, {index: state_value(values, index in floats)})
        yield line({index: 7}, {})
    for index in (min(floats), max(floats)):
        for word in [*map(float_word, FLOATS), NOT_A_NUMBER]:
            yield line({index: 1}, {index: word})
            yield line({index: word}, {index: word})
    for _ in range(80):
        before = {index: state_value(values, index in floats) for index in range(1, count) if values.below(3)}
        after = {index: state_value(values, index in floats) if values.below(4) == 0 else before.get(index, 0)
                 for index in range(1, count)}
        yield line(before, after)


def user_command(values):
    return ' '.join(map(str, [values.below(1 << 23), *(values.below(65536) for _ in range(3)), values.below(4096),
                              values.below(256), *(values.below(256) - 128 for _ in range(3))]))


def user_command_steps(values):
    yield 'usercommand\t0\t0 0 0 0 0 0 0 0 0\t0 0 0 0 0 0 0 0 0'
    yield 'usercommand\t-1\t500 1 2 3 4 5 6 7 8\t400 1 2 3 4 5 6 7 8'
    yield 'usercommand\t-1\t500 1 2 3 4 5 6 7 8\t755 1 2 3 4 5 6 7 8'
    yield 'usercommand\t-1\t500 1 2 3 4 5 6 7 8\t756 1 2 3 4 5 6 7 8'
    for field in range(9):
        after = [500, 1, 2, 3, 4, 5, 6, 7, 8]
        after[field] += 100
        yield f'usercommand\t{values.word() - (1 << 31)}\t500 1 2 3 4 5 6 7 8\t{" ".join(map(str, after))}'
    for _ in range(120):
        before, after = user_command(values).split(), user_command(values).split()
        if values.below(3):
            after[0] = str(int(before[0]) + values.below(300))
        after = [new if values.below(2) or index == 0 else old for index, (old, new) in enumerate(zip(before, after))]
        yield f'usercommand\t{values.word() - (1 << 31)}\t{" ".join(before)}\t{" ".join(after)}'


def bit_steps(values):
    """Every width in both modes, then mixtures, then bytes that no writer made."""
    for width in range(1, 33):
        mask = (1 << width) - 1
        samples = [0, 1, mask, mask >> 1, 0x5a5a5a5a & mask, values.word() & mask]
        yield 'bits\t0\t' + ' '.join(f'{value}:{width}' for value in samples)
    yield 'bits\t1\t' + ' '.join(f'{values.word() & (1 << width) - 1}:{width}' for width in [8, 16, 32] * 6)
    yield 'bits\t0\t' + ' '.join(f'{value}:{width}' for width in (-8, -16) for value in (0, 1, -1, 100, -100, -128))
    yield 'bits\t1\t' + ' '.join(f'{value}:{width}' for width in (-8, -16) for value in (0, 1, -1, 100, -100, -128))
    yield 'bits\t0\t' + ' '.join(f'{value}:8' for value in range(256))
    for _ in range(30):
        yield 'bits\t0\t' + ' '.join(f'{values.word() & (1 << width) - 1}:{width}'
                                     for width in (values.below(32) + 1 for _ in range(40)))
    for _ in range(40):
        noise = ''.join(f'{values.below(256):02x}' for _ in range(1 + values.below(40)))
        yield f'readbits\t0\t{noise}\t' + ' '.join(str(values.below(32) + 1) for _ in range(40))
    yield 'readbits\t1\t0102030405060708090a0b0c0d0e\t8 16 32 -8 -16 32 8'
    yield 'readbits\t1\t0102030405060708\t32 32 8'
    yield 'readbits\t0\t\t1'
    yield from (f'fillbytes\t{size}\t64' for size in (3, 4, 5, 16, 33))


def text_steps(values):
    everything = ''.join(f'\\x{byte:02x}' for byte in range(1, 256))
    yield from (f'writetext\t{text}' for text in ('', 'plain', '100% \\xe9t\\xe9', everything))
    yield from (f'longtext\t{length}' for length in (1022, 1023, 1024, 1025, 8190, 8191, 8192))
    for text in (b'', b'one', b'one\0two', b'a%b\xe9c\nsecond line\nthird', b'\n\nx', bytes(range(1, 256)), b'q' * 1100):
        yield f'readtext\t{text.hex()}'
    for content in (b'a', b'aaaaaaaaaaaaaaaa', b'connect "\\name\\Player\\rate\\25000"', bytes(range(256)),
                    bytes(range(256)) * 2, *(bytes(values.below(1 + 1 << values.below(8)) & 255 for _ in range(size))
                                             for size in (2, 3, 50, 300, 1500))):
        yield f'compress\t{content.hex()}'
    yield from (f'compresspattern\t{size}\t{size}' for size in (1000, 5000, 16000))
    yield from (f'hashkey\t{text}\t32' for text in ('', 'a', 'say "hello there"', 'x' * 40, 'cs 5 100%', '\\xe9\\xff'))


def channel_steps(values):
    """Two channels that talk, with every way a packet can go missing."""
    yield 'force\tshowpackets\t1'
    yield 'channel\t0\t12345'
    yield 'channel\t1\t12345'
    sent = 0
    sizes = (0, 1, 100, 1299, 1300, 1301, 2599, 2600, 2601, 16383, 16384)
    for sender in (0, 1):
        for size in sizes:
            first = sent
            yield f'send\t{sender}\t{size}\t{size + sender}'
            count = size // 1300 + 1
            yield from (f'sendmore\t{sender}' for _ in range(count - 1))
            sent += count
            yield from (f'receive\t{1 - sender}\t{index}\t0' for index in range(first, sent))
    yield 'send\t0\t16385\t1'
    # Lost, doubled, late and out of order.
    start = sent
    for size in (10, 20, 30, 40, 50):
        yield f'send\t0\t{size}\t{size}'
    yield from (f'receive\t1\t{start + index}\t0' for index in (0, 0, 2, 1, 4, 3, 4))
    start += 5
    yield 'send\t0\t4000\t9'
    yield from ['sendmore\t0'] * 3
    yield from (f'receive\t1\t{start + index}\t0' for index in (1, 0, 0, 2, 1, 1, 2, 3, 3))
    start += 4
    # A first fragment of one message, then the whole of the next.
    yield 'send\t0\t3000\t5'
    yield from ['sendmore\t0'] * 2
    yield 'send\t0\t3000\t6'
    yield from ['sendmore\t0'] * 2
    yield from (f'receive\t1\t{start + index}\t0' for index in (0, 1, 3, 2, 4, 5))
    start += 6
    # Fragments shorter than they say.
    yield 'send\t0\t1400\t5'
    yield 'sendmore\t0'
    yield from (f'receive\t1\t{start}\t{cut}' for cut in (1, 1300, 0))
    yield from (f'receive\t1\t{start + 1}\t{cut}' for cut in (1, 100, 0))
    start += 2
    # The numbers come around to the sign bit, which marks fragments: a channel ends there.
    yield f'sequences\t0\t{0x7ffffffd}\t0'
    yield f'sequences\t1\t1\t{0x7ffffffc}'
    for _ in range(3):
        yield 'send\t0\t8\t3'
    yield 'send\t0\t8\t3'
    yield from (f'receive\t1\t{start + index}\t0' for index in range(4))
    yield 'force\tshowpackets\t0'
    yield 'force\tshowdrop\t1'
    yield 'channel\t3\t-1'
    yield 'channel\t2\t-1'
    yield 'sequences\t2\t5\t0'
    yield 'send\t2\t8\t3'
    yield f'receive\t3\t{start + 4}\t0'
    yield f'receive\t3\t{start + 4}\t0'


def count_datagrams(steps):
    """How many datagrams these steps send, where each step that sends makes one."""
    return sum(step.split('\t')[0] in ('send', 'sendmore', 'clientsend', 'clientsendmore', 'serversend', 'serversendmore')
               for step in steps) - sum(step.startswith('send\t0\t16385') for step in steps)


def scramble_steps(values, sent):
    """A connection's two scrambles, with the reliable commands that make their keys."""
    commands = {0: '', 1: 'say hello', 2: 'userinfo "\\\\name\\\\a%b"', 3: 'say \\xe9\\xff caf\\xe9', 64: 'wrapped', 65: 'x'}
    yield 'force\tshowdrop\t0'
    for challenge, port in ((0, 1), (-1234567890, 40000), (values.word() - (1 << 31), 65535)):
        yield f'connection\t{challenge}\t{port}'
        for number, text in commands.items():
            yield f'servercommand\t{number}\t{text}'
            yield f'clientcommand\t{number}\t{text}'
            for size in (0, 1, 37, 1400):
                start, count = sent, 1 + (size + 20) // 1300
                yield f'clientsend\t{values.below(1 << 24)}\t{values.below(5000)}\t{number}\t{size}\t{size}'
                sent += 1
                yield from ['clientsendmore'] * (1 if size == 1400 else 0)
                sent += size == 1400
                yield from (f'serverreceive\t{index}' for index in range(start, sent))
                start = sent
                yield f'serversend\t{number}\t{size}\t{size + 1}'
                sent += 1
                yield from ['serversendmore'] * (1 if size == 1400 else 0)
                sent += size == 1400
                yield from (f'clientreceive\t{index}' for index in range(start, sent))
    # Messages that wait while a long one is still going out, and get the key of the moment they leave.
    yield 'connection\t77\t77'
    yield 'clientcommand\t1\tfirst'
    start = sent
    yield 'serversend\t1\t3000\t1'
    yield 'serversend\t1\t10\t2'
    yield 'clientcommand\t1\tsecond'
    yield 'serversendmore'
    yield 'serversend\t1\t4000\t3'
    yield 'serversend\t1\t1300\t4'
    yield 'serversend\t1\t20\t5'
    yield 'serversendmore'
    yield 'serversendmore'
    yield 'clientcommand\t1\tfirst'
    yield from (f'clientreceive\t{start + index}' for index in range(3))
    yield 'clientcommand\t1\tsecond'
    yield from (f'clientreceive\t{start + index}' for index in range(3, 11))


def lobby_steps():
    """The packets outside the channel, as id's client and server send and answer them."""
    def packet(text, ending=b''):
        return (b'\xff\xff\xff\xff' + text.encode('latin-1') + ending).hex()

    yield 'lobby\t4242'
    yield 'ask'
    yield 'toserver\t'
    yield 'toclient\t'
    yield 'ask'
    yield 'toserver\t'
    yield 'toclient\t'
    yield 'toclient\t' + packet('connectResponse')
    yield 'players\t25\t48'
    yield from ('toserver\t' + packet(text) for text in (
        'getinfo xxx', 'getinfo', 'GETINFO 12 34', 'getstatus', 'getstatus abc', 'getchallenge', 'nonsense', 'disconnect', ''))
    yield 'force\tsv_minPing\t20'
    yield 'force\tsv_maxPing\t200'
    yield 'force\tsv_privateClients\t1'
    yield 'force\tsv_hostname\tA server with spaces'
    yield 'toserver\t' + packet('getinfo xxx')
    yield 'force\trconPassword\tsecret'
    yield 'rcon\tstatus'
    yield 'rcon\tset  sv_hostname "two words"'
    yield 'toclient\t' + packet('echo hello')
    yield 'toclient\t' + packet('print\nServer is full.\n')
    yield 'toclient\t' + packet('print\n100% caf\xe9\n')
    yield 'toclient\t' + packet('challengeResponse 5')
    # Requests that the server turns down.
    yield 'lobby\t-5'
    yield 'ask'
    yield 'toserver\t'
    yield 'toclient\t' + packet('challengeResponse -77')
    yield 'user\tname\tSomeone else'
    yield 'ask'
    yield 'toserver\t'
    yield from (f'address\t{text}' for text in (
        'localhost', '1.2.3.4', '1.2.3.4:27961', '1.2.3.4:0', '1.2.3.4:65535', '1.2.3.4:70000', '1.2.3.4:-1', '1.2.3.4:x',
        '255.255.255.255', '255.255.255.255:5', '0.0.0.0', '1.2.3.4:27960:5'))


def retail_steps():
    """The first message of the game's own recording for protocol 68: its game state."""
    return ['demo\tdemos/four.dm_68']


def script():
    values = Values(6)
    steps = [*bit_steps(values), *text_steps(values), *user_command_steps(values),
             'entity\t1\t1\t0=5\t', 'entity\t0\t1\t0=3ff\t', 'entity\t1\t0\t1=9\t0=77 1=9', 'entity\t0\t0\t1=9\t0=77 1=9',
             'entity\t0\t0\t\t0=400 1=1', 'entity\t0\t0\t\t0=400',
             *state_steps('entity', ENTITY_WORDS, ENTITY_FLOATS, values),
             *state_steps('player', PLAYER_WORDS, PLAYER_FLOATS, values), *channel_steps(values)]
    steps += scramble_steps(values, count_datagrams(steps))
    steps += lobby_steps()
    return '\n'.join(steps) + '\n'
