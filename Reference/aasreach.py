# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the steps for the capture of id's reachability building, clustering and file writing (be_aas_reach.c,
be_aas_cluster.c, be_aas_optimize.c, be_aas_file.c's writing, bots_reach.c, 14.4).

Only pak0.pk3 holds area awareness files that aren't optimised, so this capture mounts it alone: its maps and
their files agree. Each map is loaded with `forcereachability`, its frames run until it is ready, and the lumps
and the written file are summed up. The first map is then loaded again with its new file kept and
`forceclustering` and `aasoptimize` set, so only the clusters are made again and the file written is optimised.
"""

# The maps built: a small one first, with grapple hook reachabilities, then ones with jump pads and teleporters
# (q3dm17), water and lava (q3dm12) and bobbing platforms (q3dm19, q3tourney6). No retail map has a ladder or an
# elevator.
REACH_MAPS = ['q3tourney5', 'q3dm17', 'q3dm12', 'q3dm19', 'q3tourney6']
# The archive the capture mounts.
ARCHIVES = ['pak0.pk3']


def map_steps(name):
    """The steps that build one map's reachabilities and clusters and write its file."""
    return [f'loadmap\tmaps/{name}.bsp', 'aassetup', f'aasload\t{name}', 'reachbuild\t0.05\t100000', 'aaslumps',
            f'reachfile\thome/baseq3/maps/{name}.aas', 'aasshutdown']


def retail_steps():
    """The steps for every map, then the clusters alone again with the file optimised."""
    steps = ['botvar\tforcereachability\t1', 'botvar\tgrapplereach\t1']
    for index, name in enumerate(REACH_MAPS):
        steps += map_steps(name) + (['botvar\tgrapplereach\t0'] if index == 0 else [])
    first = REACH_MAPS[0]
    steps += ['botvar\tforcereachability\t0', 'botvar\tforceclustering\t1', 'botvar\taasoptimize\t1',
              f'loadmap\tmaps/{first}.bsp', 'aassetup', f'aasload\t{first}', 'aaslumps', 'reachbuild\t0.05\t100',
              'aaslumps', f'reachfile\thome/baseq3/maps/{first}.aas', 'aasshutdown']
    return steps
