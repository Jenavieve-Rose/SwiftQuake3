#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the script for the capture of entities in the world of id's server (idcapture.py).

The maps are those of collision.py. Entities are placed and moved at random between the questions, so that the lists
that id keeps them in change all the time.
"""
import collision


def entity_steps(seed):
    """Rounds of moves, each followed by every kind of question."""
    steps = ['world']
    for _ in range(6):
        steps += [f'place\t{seed}\t60', 'sectors', f'nearby\t{seed + 1}\t60\t1024', f'nearby\t{seed + 2}\t20\t2',
                  f'hits\t{seed + 3}\t80\tbox', f'hits\t{seed + 4}\t40\tcapsule', f'contents\t{seed + 5}\t60']
        seed += 10
    return steps


def script():
    """The text of the capture script."""
    maps = [('room', collision.room()), ('halls', collision.halls())]
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome']
    steps += [f'loose\tdata/baseq3/maps/{name}.bsp\t={collision.escaped(data)}' for name, data in maps]
    steps += ['pak\tdata/baseq3/pak0.pk3\tdefault.cfg\t=', 'mount']
    for index, (name, _) in enumerate(maps):
        steps += [f'loadmap\tmaps/{name}.bsp', *entity_steps(1000 * (index + 1))]
    return '\n'.join(steps) + '\n'
