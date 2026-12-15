# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the scripts for the capture of the game's shared movement and item rules (idcapture.py, id/movement.c).

The hand-made script plays on collision.py's room, which has a pool, a slick ramp, a clip brush and curves, and
runs the rules that need no map. The retail script plays on every map of id's archives, from its spawn points.
Both traces are long, so a summary with a digest of each step is pinned (summary).
"""
import collision
import idcapture

# Every way a player can be set up (SetUpPlayer in id/movement.c).
MODES = ['walk', 'flight', 'haste', 'invulnerable', 'noclip', 'spectator', 'dead', 'freeze', 'fixed', 'grapple',
         'quiet']

# Places in the room: on the floor, above the pool, on the ramp, on the clip brush, inside the column and on the hill.
ROOM_STARTS = ['100 -200 40', '300 -300 80', '-160 -200 140', '-380 190 160', '0 -320 64', '-50 250 100']

# What only sets up the capture, and so has nothing to compare.
SETUP_VERBS = (b'force', b'loose', b'pak', b'mount')


def room_steps():
    """Steps on the room: each mode from two places, and the walk from all six."""
    steps = ['loadmap\tmaps/room.bsp']
    seed = 1000
    for index, mode in enumerate(MODES):
        for start in (ROOM_STARTS[index % 6], ROOM_STARTS[(index + 3) % 6]):
            seed += 1
            steps.append(f'movement\t{seed}\t300\t{start}\t{mode}')
    for start in ROOM_STARTS:
        seed += 1
        steps.append(f'movement\t{seed}\t600\t{start}\twalk')
    return steps


def rule_steps():
    """Steps for the rules that need no map: trajectories, items, jump pads and finding items."""
    steps = ['trajectories\t1\t3000', 'grabs\t2\t4000', 'jumppads\t3\t2000', 'items']
    steps += [f'finditem\tweapon\t{number}' for number in range(1, 11)]
    steps += [f'finditem\tpowerup\t{number}' for number in range(0, 15)]
    steps += [f'finditem\tholdable\t{number}' for number in range(1, 3)]
    return steps


def script():
    """The text of the hand-made capture script."""
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/room.bsp\t={collision.escaped(collision.room())}',
             'pak\tdata/baseq3/pak0.pk3\tdefault.cfg\t=', 'mount', *room_steps(), *rule_steps()]
    return '\n'.join(steps) + '\n'


def retail_steps(maps):
    """Steps for the player's own maps: a walk from three spawn points on each, and every mode on three maps."""
    steps = []
    for number, name in enumerate(maps):
        steps.append(f'loadmap\t{name}')
        steps += [f'movement\t{100 + number * 10 + spawn}\t400\t{spawn}\twalk' for spawn in range(3)]
        if name in collision.TRACED_MAPS:
            steps += [f'movement\t{5000 + number * 20 + index}\t300\t{index % 4}\t{mode}'
                      for index, mode in enumerate(MODES)]
    return steps


def summary(trace):
    """Each step but the setting up, with the digest of its rows, or for a map its own row."""
    lines = []
    for block in trace.removeprefix(b'> ').split(b'\n> '):
        step, *rows = block.splitlines()
        if step.startswith(SETUP_VERBS):
            continue
        if step.startswith(b'loadmap'):
            lines.append(b'\t'.join([step, *(row for row in rows if row.startswith(b'map\t'))]))
        else:
            lines.append(idcapture.digest_row(step.decode(), [idcapture.without_messages(rows)]))
    return b'\n'.join(lines) + b'\n'
