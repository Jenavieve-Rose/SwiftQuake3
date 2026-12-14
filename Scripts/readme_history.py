# SPDX-License-Identifier: GPL-2.0-or-later
"""The README's figures about the original engine: its story, its parts, its network code and its bytecode.

Dates and timings come from John Carmack's .plan files of 1998 and 1999. Limits come from id's source: see
qcommon/qcommon.h, server/sv_snapshot.c, renderer/tr_local.h and qcommon/vm.c.
"""
from readme_drawing import Figure


def timeline(theme):
    events = [('Mar 1998', 'A new renderer, for 3D cards only', "Planned on top of Quake II's game and network code."),
              ('Jun 1998', 'The game becomes multiplayer only', 'One player fights bots. The rest of the engine is rewritten too.'),
              ('Nov 1998', 'Mods in C, run by a virtual machine', 'It replaces a plan to use Java.'),
              ('Jan 1999', 'Shown at Macworld', 'Windows, Mac and Linux versions are promised together.'),
              ('Apr 1999', 'Q3Test', 'The public test comes out on the Mac first.'),
              ('May 1999', 'A second processor draws', "About 35% faster on average on Carmack's own machine."),
              ('Aug 1999', 'Bytecode is compiled on loading', 'Mods now run almost as fast as native code.'),
              ('Dec 1999', 'Quake III Arena ships', ''),
              ('Dec 2000', 'Team Arena', 'The official expansion, with team games and new items.'),
              ('Aug 2005', 'The source is released', 'Under the GPL. This port begins from that code.')]
    f = Figure('Timeline of Quake III Arena from March 1998 to August 2005', 100 + 46 * len(events), theme)
    f.heading('From plan to source release', 'Not to scale.')
    f.line([(150, 96), (150, 96 + 46 * (len(events) - 1))], 'soft', 2)
    for index, (date, name, note) in enumerate(events):
        y, large = 96 + 46 * index, name in ('Quake III Arena ships', 'The source is released')
        f.box(143, y - 7, 14, 14, 'warm' if large else 'cool', 7)
        f.text(128, y + 5, date, 13, 'soft', 600, 'end')
        f.text(176, y + (5 if not note else -2), name, 15, weight=650)
        f.text(176, y + 16, note, 13, 'soft')
    return f


def classic(theme):
    f = Figure('How the parts of the original engine fit together', 438, theme)
    f.heading('Inside the original engine', 'Level tools prepare the hard work in advance. The engine runs three small programs in a sandbox.')

    def card(x, y, width, name, notes, fill='panel', stroke='line', height=62):
        f.box(x, y, width, height, fill, 8, stroke)
        f.text(x + width / 2, y + 25, name, 14, weight=600, anchor='middle')
        for index, note in enumerate(notes):
            f.text(x + width / 2, y + 43 + 15 * index, note, 12, 'soft', anchor='middle')
    f.text(28, 100, 'Before the game', 13, 'soft', 600)
    card(28, 112, 180, 'Radiant', ['draws the level'])
    card(250, 112, 280, 'q3map', ['BSP tree, visibility and lightmaps'])
    card(572, 112, 280, 'bspc', ['areas and routes for the bots'])
    f.line([(208, 143), (244, 143)], 'soft', 2, True)
    f.line([(530, 143), (566, 143)], 'soft', 2, True)
    f.text(28, 212, 'While playing', 13, 'soft', 600)
    card(28, 224, 398, 'Server', ['owns the world, 20 frames a second'], 'tint', 'warm')
    card(454, 224, 398, 'Client', ['input, drawing and sound, as fast as it can'], 'cooltint', 'cool')
    f.text(440, 260, '\u21c4', 18, 'soft', anchor='middle')
    card(28, 304, 190, 'game.qvm', ['the rules'], 'surface', 'warm')
    card(236, 304, 190, 'botlib', ['the bots'], 'surface', 'warm')
    card(454, 304, 190, 'cgame.qvm', ['prediction and HUD'], 'surface', 'cool')
    card(662, 304, 190, 'ui.qvm', ['menus'], 'surface', 'cool')
    f.text(440, 400, 'All of it shares one core: files, console, network messages and collision.', 13, 'soft', anchor='middle')
    return f


def snapshots(theme):
    f = Figure('How Quake III sends only what changed since the last snapshot the client confirmed', 344, theme)
    f.heading('Sending only what changed', 'Each snapshot is compared with the last one the client confirmed. A lost packet is never sent again.')
    rows = [('1', 'Everything', 'nothing is confirmed yet', 'arrives', True),
            ('2', 'Changes since 1', '', 'lost', False),
            ('3', 'Changes since 1', "covers what 2 held", 'arrives', True),
            ('4', 'Changes since 3', '', 'arrives', True)]
    f.text(44, 104, 'Server', 14, weight=600)
    f.text(836, 104, 'Client', 14, weight=600, anchor='end')
    for index, (number, name, note, end, arrives) in enumerate(rows):
        y = 118 + 50 * index
        f.box(28, y, 130, 38, 'cooltint', 6, 'cool')
        f.text(93, y + 24, f'Snapshot {number}', 14, weight=600, anchor='middle')
        f.text(440, y + 13, name + (f': {note}' if note else ''), 13, anchor='middle')
        f.line([(168, y + 23), (708 if arrives else 560, y + 23)], 'cool' if arrives else 'warm', 2, True)
        f.box(722, y, 130, 38, 'cooltint' if arrives else 'surface', 6, 'cool' if arrives else 'warm', not arrives)
        f.text(787, y + 24, end, 14, anchor='middle')
    return f


def bytecode(theme):
    tests = [('Q3demo1', [('Native DLL', 52.9), ('Compiled', 50.2), ('Interpreted', 43.9)]),
             ('Q3demo2', [('Native DLL', 50.1), ('Compiled', 46.5), ('Interpreted', 38.7)])]
    f = Figure('Frame rates Carmack measured for native, compiled and interpreted game code', 236, theme)
    f.heading('What the sandbox cost', 'Frames per second in two recorded games, as John Carmack reported on 16 August 1999.')
    for place, (name, rows) in enumerate(tests):
        left = 122 + 420 * place
        f.text(left, 104, name, 14, weight=600)
        for index, (kind, rate) in enumerate(rows):
            y = 118 + 32 * index
            f.text(left - 10, y + 14, kind, 13, anchor='end')
            f.bar(left, y, rate / 52.9 * 230, 18, 'warm')
            f.text(left + rate / 52.9 * 230 + 9, y + 14, rate, 13, 'soft')
    return f


FIGURES = {'timeline': timeline, 'classic': classic, 'snapshots': snapshots, 'bytecode': bytecode}
