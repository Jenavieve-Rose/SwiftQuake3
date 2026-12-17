# SPDX-License-Identifier: GPL-2.0-or-later
"""The retail steps of the bots' characters and fuzzy weights (be_ai_char.c, be_ai_weight.c), for idcapture.py.

Every character file of the retail archives is loaded at skills 1, 2.5, 3, 4, 4.7 and 5 (the last four with
`bot_reloadcharacters` off, so later skills reuse what the first ones read), its characteristics written each time,
then the characters are freed for the next file. Every weight file (`bots/*_i.c`, `bots/*_w.c`, `fw_items.c`,
`fw_weap.c`) is read, written whole and evaluated for twelve drawn inventories, plainly and undecided, then evolved
once and written again. The verbs are Reference/id/bots_weights.c's.
"""

CHARACTER_SKILLS = ['1', '2.5', '3', '4', '4.7', '5']
INVENTORY_DRAWS = 12


def is_character(name):
    """Whether an archive entry is a character file the steps load."""
    return name.lower().startswith('botfiles/bots/') and name.lower().endswith('_c.c')


def is_weights(name):
    """Whether an archive entry is a weight file the steps read."""
    lower = name.lower()
    return ((lower.startswith('botfiles/bots/') and lower.endswith(('_i.c', '_w.c')))
            or lower in ('botfiles/fw_items.c', 'botfiles/fw_weap.c'))


def retail_steps(names):
    """The steps for the archive entries `names`: characters first, then weights, each in name order."""
    steps = ['botrandom\t1']
    for name in sorted(filter(is_character, names), key=str.lower):
        file = name[len('botfiles/'):]
        steps += [f'character\t{file}\t{skill}' for skill in CHARACTER_SKILLS] + ['charshutdown']
    for number, name in enumerate(sorted(filter(is_weights, names), key=str.lower)):
        file = name[len('botfiles/'):]
        steps += [f'weights\t0\t{file}', f'weighteval\t0\t{number + 1}\t{INVENTORY_DRAWS}',
                  f'weightundecided\t0\t{number + 1}\t{INVENTORY_DRAWS}', 'weightevolve\t0', 'weightdump\t0',
                  'weightshutdown']
    return steps
