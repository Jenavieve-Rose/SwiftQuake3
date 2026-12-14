# SPDX-License-Identifier: GPL-2.0-or-later
"""The script that ioquake3 runs for its `sq3_network` command: protocol 71 and IPv6 addresses.

1.32b has neither (design doc D-13, D-15), so this is the only network capture that isn't from id's own code. Each
line is a step, with tabs between its fields. The verbs are explained in capture/sq3_network.c.
"""

ADDRESSES = [
    'localhost', '1.2.3.4', '1.2.3.4:27961', '1.2.3.4:70000', '1.2.3.4:x', '10.0.0.1:0',
    '::1', '[::1]', '[::1]:27961', '[::1]:0', '[::1]:70000', '[::1]:x', '[::1]27961',
    '2001:db8::1', '2001:DB8:0:0:0:0:0:1', '[2001:db8::1:0:0:1]:5', '1:2:3:4:5:6:7:8', '1:0:0:2:0:0:0:3', '::',
    '::ffff:1.2.3.4', '::1.2.3.4', 'ff04::696f:7175:616b:6533', 'fe80::1%lo0', '[fe80::1%lo0]:27961',
    '1:2:3:4:5:6:7', '12345::1', '[::1', '1:2:3:4:5:6:7:8:9',
]


def packet(text):
    """The hexadecimal of a packet outside any connection."""
    return (b'\xff' * 4 + text.encode('latin-1')).hex()


def channel_steps():
    """Two connections with checksums: whole messages, parts, packets that were changed, and the last numbers."""
    sent = 0
    for client, port, challenge in ((0, 12345, 1366370681), (2, 65535, -77)):
        server = client + 1
        yield f'channel\t{client}\t{port}\t{challenge}'
        yield f'channel\t{server}\t{port}\t{challenge}'
        for sender, receiver in ((client, server), (server, client)):
            for size in (0, 1, 100, 1299):
                yield f'send\t{sender}\t{size}\t{size}'
                yield f'receive\t{receiver}\t{sent}\t-1'
                sent += 1
            for size in (1300, 2000, 2600):
                yield f'send\t{sender}\t{size}\t{size}'
                for _ in range(size // 1300):
                    yield f'sendmore\t{sender}'
                for _ in range(size // 1300 + 1):
                    yield f'receive\t{receiver}\t{sent}\t-1'
                    sent += 1
            # One bit of the number, the port, the checksum or the body is wrong. Then the same packet, whole.
            yield f'send\t{sender}\t8\t5'
            for changed in (0, 3, 4, 6, 9, 13, -1, -1):
                yield f'receive\t{receiver}\t{sent}\t{changed}'
            sent += 1
        yield f'sequences\t{client}\t2147483646\t0'
        for size in (10, 1400):
            yield f'send\t{client}\t{size}\t3'
            yield f'receive\t{server}\t{sent}\t-1'
            sent += 1
        yield f'sendmore\t{client}'
        yield f'receive\t{server}\t{sent}\t-1'
        sent += 1
    # The other side of a connection has another challenge.
    yield 'channel\t0\t1\t5'
    yield 'channel\t1\t1\t6'
    yield 'send\t0\t20\t1'
    yield f'receive\t1\t{sent}\t-1'


def lobby_steps():
    """A client joins the server in the same process, and others ask it for its facts."""
    for port, challenge in ((4242, 123456789), (65531, -5)):
        yield f'lobby\t{port}\t{challenge}'
        yield 'ask'
        yield 'toserver\t'
        # An answer to another client's request.
        yield 'toclient\t' + packet('challengeResponse 5 77 71')
        yield 'toclient\t' + packet(f'challengeResponse -1234 {challenge} 71')
        yield 'ask'
        yield 'toserver\t'
        yield 'toclient\t' + packet('connectResponse 5')
        yield 'toclient\t' + packet('connectResponse')
        yield 'toclient\t' + packet('connectResponse -1234')
        for size in (12, 100, 1000):
            yield f'clientsend\t{size}\t{size}'
    for reply in ('challengeResponse 5', f'challengeResponse 5 {challenge}', f'challengeResponse 5 {challenge} 68'):
        yield f'lobby\t1\t{challenge}'
        yield 'toclient\t' + packet(reply)
        yield 'ask'
    for request in ('getchallenge', 'getchallenge 5', 'getchallenge 5 Quake3Arena', 'getchallenge 5 Another',
                    'getinfo xxx', 'getinfo'):
        yield 'toserver\t' + packet(request)


def script():
    return '\n'.join([*channel_steps(), *lobby_steps(), *(f'address\t{text}' for text in ADDRESSES)]) + '\n'
