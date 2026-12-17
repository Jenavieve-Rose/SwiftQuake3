# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the scripts for the capture of id's movement prediction (be_aas_move.c, bots_movement.c, T14.4).

The made-up script runs every movement verb on aas.py's room and AAS file twice: with id's settings, then with some
changed by `botvar` and the file loaded again, as AAS_LoadMap reads them. The retail steps run 1,000 predictions on
each of aas.py's three retail maps, with the other verbs around them.
"""
import aas
import collision

# The configuration file the file system needs to start.
CONFIG = b'// made up\n'
# Settings the second pass of the made-up script changes, and their values.
CHANGED_SETTINGS = [('phys_gravity', '600'), ('phys_maxstep', '24'), ('phys_friction', '4'), ('phys_jumpvel', '300'),
                    ('phys_maxsteepness', '0.6'), ('rs_maxjumpfallheight', '300')]


def movement_steps(seed, count):
    """Every movement verb on the loaded file, each with a seed of its own; `count` predictions."""
    return ['aassettings', f'aaspredict\t{seed}\t{count}', f'aashitbox\t{seed + 1}\t{count // 5}',
            f'aasjumps\t{seed + 2}\t{count // 5}', f'aasground\t{seed + 3}\t{count // 5}',
            f'aasphysics\t{seed + 4}\t{count // 5}']


def script():
    """The text of the capture script of the made-up room."""
    escaped = collision.escaped
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/room.bsp\t={escaped(aas.with_entities(collision.room(), aas.ENTITY_TEXT))}',
             f'loose\tdata/baseq3/maps/room.aas\t={escaped(aas.aas_file())}',
             f'loose\tdata/baseq3/default.cfg\t={escaped(CONFIG)}', 'mount', 'loadmap\tmaps/room.bsp',
             'aassetup', f'aasload\troom\t{aas.CHECKSUM}', 'aasframe\t0.05', *movement_steps(10, 500)]
    steps += [f'botvar\t{name}\t{value}' for name, value in CHANGED_SETTINGS]
    steps += [f'aasload\troom\t{aas.CHECKSUM}', 'aasframe\t0.1', *movement_steps(20, 300), 'aasshutdown']
    return '\n'.join(steps) + '\n'


def retail_steps():
    """The steps for the retail maps: each loaded on its own, then 1,000 predictions and the other verbs."""
    steps = ['botvar\tmax_aaslinks\t6144']
    for index, name in enumerate(aas.RETAIL_MAPS):
        steps += [f'loadmap\tmaps/{name}.bsp', 'aassetup', f'aasload\t{name}', f'aasframe\t{index + 1}',
                  *movement_steps(1000 * (index + 1), 1000), 'aasshutdown']
    return steps
