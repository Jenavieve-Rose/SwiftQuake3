# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the scripts for the capture of id's routing (be_aas_route.c, be_aas_routealt.c, bots_routing.c, T14.3).

The made-up script runs every routing verb on aas.py's room and AAS file, then again with its middle area closed.
The retail steps run 5,000 route queries on each of three retail maps chosen for their clusters and portals, with
the other verbs around them. The caches are given room enough that none is freed, so the counts of the floods are
the same in the port, whose caches are bounded by `max_routingcache` (DIFFERENCES.md, "Bot routing").
"""
import aas
import collision

# The configuration file the file system needs to start.
CONFIG = b'// made up\n'
# Retail maps for routing: q3dm1 has two clusters and no portals, q3dm7 14 clusters and 61 portals, q3dm11 19 and 126.
ROUTE_MAPS = ['q3dm7', 'q3dm1', 'q3dm11']
# A cache bound no run reaches, in kilobytes.
LARGE_CACHE = 1 << 20


def routing_steps(seed, count):
    """Every routing verb on the loaded, routed file, each with a seed of its own; `count` route queries."""
    return [f'routes\t{seed}\t{count}', 'routestats', f'predicts\t{seed + 1}\t{count // 5}',
            f'altroutes\t{seed + 2}\t{count // 50}', f'hides\t{seed + 3}\t{count // 20}',
            f'bestareas\t{seed + 4}\t{count // 5}', f'botrandom\t{seed + 5}', f'randomgoals\t{seed + 6}\t{count // 25}',
            f'reachwalk\t{seed + 7}\t{count // 20}', f'jumppads\t{seed + 8}\t{max(4, count // 250)}', 'routestats',
            f'enableareas\t{seed + 9}\t{max(8, count // 125)}', f'routes\t{seed + 10}\t{count // 5}', 'routestats']


def script():
    """The text of the capture script of the made-up room."""
    escaped = collision.escaped
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/room.bsp\t={escaped(aas.with_entities(collision.room(), aas.ENTITY_TEXT))}',
             f'loose\tdata/baseq3/maps/room.aas\t={escaped(aas.aas_file())}',
             f'loose\tdata/baseq3/default.cfg\t={escaped(CONFIG)}', 'mount', f'botvar\tmax_routingcache\t{LARGE_CACHE}',
             'loadmap\tmaps/room.bsp', 'aassetup', f'aasload\troom\t{aas.CHECKSUM}', 'routes\t1\t4', 'routeframe\t0.05',
             'routetables', 'routeframe\t0.1', *routing_steps(10, 500)]
    steps += [f'aasload\troom\t{aas.CHECKSUM}', 'routeframe\t0.2', 'routetables', *routing_steps(30, 250), 'aasshutdown']
    return '\n'.join(steps) + '\n'


def retail_steps():
    """The steps for the retail maps: each loaded on its own and routed, then 5,000 route queries and the rest."""
    steps = ['botvar\tmax_aaslinks\t6144', f'botvar\tmax_routingcache\t{LARGE_CACHE}']
    for index, name in enumerate(ROUTE_MAPS):
        steps += [f'loadmap\tmaps/{name}.bsp', 'aassetup', f'aasload\t{name}', f'routeframe\t{index + 1}',
                  'routetables', *routing_steps(1000 * (index + 1), 5000), 'aasshutdown']
    return steps
