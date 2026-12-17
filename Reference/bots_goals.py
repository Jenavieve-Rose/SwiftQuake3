# SPDX-License-Identifier: GPL-2.0-or-later
"""The retail steps of the bots' goals, movement and weapons (be_ai_goal.c, be_ai_move.c, be_ai_weap.c), for
idcapture.py.

The whole library is set up once on the retail archives, then each map is loaded and given its first frames. On
each: the item configuration, the level items, the items' entities over two frames, then for several retail bots
their item and weapon weights, long-term and nearby goal choices over drawn inventories, weapon choices, and every
weapon's information; then bots walking between level items. The verbs are Reference/id/bots_goals.c's.
"""

MAPS = ['q3dm1', 'q3dm17', 'q3tourney2']
BOTS = ['sarge', 'anarki', 'doom', 'klesk', 'xaero']
CHOICES = 40
RUNS = 24
FRAMES = 80


def map_steps(index, name):
    """The steps for one map, the `index`th, whose times and seeds follow from it."""
    start = 10 * (index + 1)
    seed = 1000 * (index + 1)
    steps = [f'loadmap\tmaps/{name}.bsp', f'botmap\t{name}', f'botframe\t{start}', f'botframe\t{start}.1',
             'iteminfo', 'levelitems', f'goalentities\t100\t{seed}', f'botframe\t{start}.2',
             f'goalentities\t100\t{seed + 1}']
    for number, bot in enumerate(BOTS):
        steps += [f'itemweights\t1\tbots/{bot}_i.c', f'goalchoose\t1\t{seed + 10 + number}\t{CHOICES}',
                  f'weaponweights\t1\tbots/{bot}_w.c', f'fightweapon\t1\t{seed + 20 + number}\t{CHOICES}']
    steps += ['goalavoid\t1\t2\t5', 'goalavoid\t1\t3\t0', 'weaponinfo\t1',
              f'goalmove\t1\t1\t{seed + 30}\t{RUNS}\t{FRAMES}\t{start}.2']
    return steps


def retail_steps():
    """The steps for the retail maps, after the archives are mounted."""
    steps = ['botrandom\t1', 'botvar\tmaxclients\t64', 'botvar\tmaxentities\t1024', 'botvar\tg_gametype\t0',
             'botsetup', 'goalstate\t1', 'movestate', 'weaponstate']
    for index, name in enumerate(MAPS):
        steps += map_steps(index, name)
    return steps + ['botshutdown']
