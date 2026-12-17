#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Draws the README's charts and diagrams into Docs/Images, one SVG for light pages and one for dark.

Progress comes from the checklist in Docs/DesignDoc.html, and sizes from the tree. Facts about the retail data
and id's source are those of the design doc's section 3. Run it after a phase closes, and check the README's
own numbers against what it prints.
"""
import json
import re
from pathlib import Path

import readme_history
from readme_drawing import THEMES, Figure, bars

ROOT = Path(__file__).resolve().parent.parent
IMAGES = ROOT / 'Docs/Images'


def phases():
    """Returns (number, title, ticked, total) for each phase of the design doc's checklist."""
    page = (ROOT / 'Docs/DesignDoc.html').read_text()
    state = json.loads(re.search(r'id="state">(.*?)</script>', page, re.S).group(1))
    found = []
    for section in state['sections']:
        if section['kind'] == 'prose':
            continue
        rows = [row for group in ('chunks', 'tests', 'audit') for row in section[group]]
        number, title = re.match(r'Phase (\d+) — (.*)', section['title']).groups()
        found.append((int(number), title, sum(row['done'] for row in rows), len(rows)))
    return found


def capture_rows():
    """Returns {subject: lines} over the pinned fixtures."""
    subjects = {'Maths': ['math.txt'], 'Keys and editing': ['keys.txt', 'edit-field.txt'],
                'File system': ['files-search.txt', 'files-pure.txt', 'files-handles.txt', 'deflate.tsv'],
                'Frame clock and startup': ['host-clock.txt', 'startup.txt'],
                'Commands and variables': ['command-buffer.txt', 'command-tokens.tsv', 'cvars.txt', 'cvar-limit.txt'],
                'Text and scripts': ['text.txt', 'script-tokens.txt'],
                'Game data': ['assets-images.txt', 'assets-models.txt', 'assets-materials.txt', 'retail-assets.tsv'],
                'Collision': ['collision.txt', 'retail-collision.tsv'],
                'Virtual machine': ['virtual-machine.txt', 'retail-virtual-machine.txt'],
                'Network messages': ['network.txt', 'protocol-71.txt', 'retail-game-state.txt'],
                'Server': ['world.txt', 'retail-server.txt', 'server-game-state.txt', 'retail-clients.txt',
                           'retail-snapshots.txt', 'retail-commands.txt'],
                'Client and demos': ['retail-demo.txt', 'retail-timedemo.txt', 'retail-damaged-demos.txt',
                                     'client-input.txt'],
                'Movement': ['movement.tsv', 'retail-movement.tsv', 'movement-library.txt'],
                'Renderer': ['assets-textures.txt', 'assets-shaders.txt', 'assets-stages.txt', 'assets-deforms.txt', 'assets-sky.txt', 'assets-fog.txt', 'assets-portal.txt', 'assets-flares.txt', 'retail-textures.tsv',
                             'retail-materials.tsv'],
                'World renderer': ['assets-world.txt', 'retail-world.tsv'],
                'Sound': ['retail-director.txt', 'director-script.txt'],
                'Films': ['assets-roq.txt', 'retail-roq.tsv'],
                'Bot scripts': ['bots-script.txt', 'bots-precompiler.txt', 'bots-structures.txt', 'bots-handles.txt',
                                'retail-bot-scripts.tsv'],
                'Bot navigation': ['bots-aas.txt', 'bots-routing.txt', 'bots-movement.txt', 'retail-aas.tsv',
                                   'retail-aas-movement.tsv', 'retail-routing.tsv', 'retail-reach.tsv'],
                'Bot AI': ['bots-weights.txt', 'bots-chat.txt', 'bots-goals.txt', 'retail-bot-ai.tsv',
                           'retail-bot-chat.tsv', 'retail-bot-goals.tsv'],
                'Bots in the game': ['bot-input.tsv', 'bot-library-calls.tsv', 'bot-layouts.txt', 'retail-bot-match.txt'],
                'Build identity': ['reference-identity.tsv']}
    files = {file.name: file for file in [*ROOT.glob('Engine/Tests/*/Fixtures/*'), *ROOT.glob('Reference/Fixtures/*')]
             if file.suffix in ('.txt', '.tsv')}
    assert sorted(files) == sorted(name for names in subjects.values() for name in names), sorted(files)
    return {subject: sum(len(files[name].read_text().splitlines()) for name in names)
            for subject, names in subjects.items()}


def roadmap(theme):
    rows = phases()
    f = Figure('Progress of the eighteen phases', 118 + 27 * len(rows), theme)
    f.heading('Eighteen phases, each behind a gate',
              'Checklist items in each phase: work, tests and audit checks. A box is ticked only when its evidence exists.')
    f.box(28, 82, 12, 12, 'warm', 3)
    f.text(46, 93, 'Done', 13, 'soft')
    f.box(96, 82, 12, 12, 'track', 3)
    f.text(114, 93, 'To do', 13, 'soft')
    for index, (number, title, done, total) in enumerate(rows):
        y = 112 + 27 * index
        f.text(50, y + 13, number, 13, 'soft', anchor='end')
        f.text(62, y + 13, title, 14, weight=600 if done else 400)
        f.bar(380, y + 1, total * 16.5, 15, 'track')
        if done:
            f.bar(380, y + 1, done * 16.5, 15, 'warm')
        f.text(390 + total * 16.5, y + 13, 'closed' if done == total else total, 13, 'ink' if done else 'soft')
    return f


def source(theme):
    ported = [('Bots (botlib)', 34_690), ('Core (qcommon)', 30_217), ('Renderer', 24_250), ('Client', 15_757),
              ('Server', 8_980)]
    modules = [('Rules (game)', 50_502), ('HUD (cgame)', 27_887), ('Menus (q3_ui)', 24_910),
               ('Team Arena (ui)', 16_374)]
    f = Figure('Lines of C to port, by part of the engine and the game', 446, theme)
    f.heading('What there is to port', "Lines of C in id's source release that become Swift before version 1.0.")
    scale = 560 / 50_502
    for top, fill, name, rows in ((92, 'warm', 'The engine', ported), (280, 'cool', 'The game modules', modules)):
        f.box(28, top, 12, 12, fill, 3)
        f.text(46, top + 11, f'{name}: {sum(value for _, value in rows):,} lines', 14, weight=600)
        bars(f, rows, 170, top + 25, max(v for _, v in rows) * scale, lambda _, fill=fill: fill,
             lambda value: f'{value:,}', 30)
    return f


def retail(theme):
    counts = [('JPEG images', 1132), ('TGA images', 787), ('Sounds', 614), ('Models', 372), ('Skins', 288),
              ('Maps', 36), ('Bot maps', 36), ('Shader scripts', 30), ('Videos', 11)]
    sizes = {'JPEG images': 26.6, 'TGA images': 78.5, 'Sounds': 218.9, 'Models': 60.4, 'Skins': None, 'Maps': 132.7,
             'Bot maps': 28.6, 'Shader scripts': 0.6, 'Videos': 122.6}
    f = Figure('Number and size of the files in the retail game, by kind', 402, theme)
    f.heading("What is inside the game's nine archives",
              '3,597 files once newer archives override older ones, 673 MB unpacked. The main kinds:')
    f.text(150, 100, 'Number of files', 13, 'soft', 600)
    f.text(520, 100, 'Size unpacked, in MB', 13, 'soft', 600)
    bars(f, counts, 150, 112, 240, lambda _: 'warm', lambda value: f'{value:,}', 31)
    for index, (label, _) in enumerate(counts):
        y, value = 112 + 31 * index, sizes[label]
        f.bar(520, y, max(2, (value or 0) / 218.9 * 270), 18, 'cool')
        f.text(529 + max(2, (value or 0) / 218.9 * 270), y + 14, f'{value:,}' if value else 'under 0.1', 13, 'soft')
    return f


def parity(theme):
    rows = sorted(capture_rows().items(), key=lambda row: -row[1])
    total = sum(value for _, value in rows)
    others = [row for row in rows if row[0] != 'Maths']
    f = Figure('Lines of reference captures the port is checked against', 502, theme)
    f.heading(f'{total:,} lines of reference captures to match',
              "Nearly all come from id's own C code. The tests and the parity script check every line.")
    f.text(28, 146, f'{dict(rows)["Maths"]:,}', 46, weight=700)
    f.text(28, 174, 'are maths: 1,000 seeded inputs', 14, 'soft')
    f.text(28, 194, 'for each function, compared', 14, 'soft')
    f.text(28, 214, 'bit for bit.', 14, 'soft')
    f.line([(268, 100), (268, 474)])
    f.text(462, 112, 'All other lines, by subject', 13, 'soft', 600)
    bars(f, others, 462, 126, 320, lambda _: 'warm', lambda value: f'{value:,}', 36)
    return f


def layers(theme):
    table = [('Apps', [('SwiftQuake3', 'the Mac app', 1), ('q3tool', 'command line', 1)]),
             ('Backends', [('MetalRenderer', 'Metal 4', 0), ('Audio', 'PHASE', 0)]),
             ('Game', [('Host', 'clock, events', 1), ('Client', 'view, demos', 0), ('Server', 'world, clients', 0),
                       ('BotLibrary', 'navigation', 0)]),
             ('Runtime', [('VM', 'QVM bytecode', 1), ('Networking', 'UDP, deltas', 1), ('Collision', 'traces', 1)]),
             ('Data', [('Assets', 'maps, models, art', 1), ('FileSystem', 'PK3, saved files', 1)]),
             ('Core', [('Commands', 'console, keys', 1), ('Foundation', 'maths, text', 1)])]
    f = Figure('The thirteen engine modules and two programs, in layers', 520, theme)
    f.heading('Thirteen modules, and nothing depends upward',
              "A module can only import what the package lists for it, so the compiler enforces the layers.")
    f.box(28, 82, 12, 12, 'tint', 3, 'warm')
    f.text(46, 93, 'Has working code', 13, 'soft')
    f.box(172, 82, 12, 12, 'surface', 3, 'soft', True)
    f.text(190, 93, 'Planned', 13, 'soft')
    for index, (layer, modules) in enumerate(table):
        y = 112 + 65 * index
        f.box(28, y, 824, 56, 'panel', 8)
        f.text(44, y + 33, layer, 14, 'soft', 600)
        width = (718 - 10 * (len(modules) - 1)) / len(modules)
        for place, (name, note, built) in enumerate(modules):
            x = 126 + place * (width + 10)
            f.box(x, y + 7, width, 42, 'tint' if built else 'surface', 6, 'warm' if built else 'soft', not built)
            f.text(x + width / 2, y + 25, name, 14, weight=600, anchor='middle')
            f.text(x + width / 2, y + 41, note, 12, 'soft', anchor='middle')
    return f


def search(theme):
    places = [('home/mod', 'your saved files for the mod', 'folder'), ('data/mod/pak0.pk3', 'the mod', 'found'),
              ('data/mod', '', 'folder'), ('home/baseq3', 'your saved files', 'folder'),
              ('data/baseq3/pak1.pk3', 'newer archives first', 'shadow'), ('data/baseq3/pak0.pk3', '', 'shadow'),
              ('data/baseq3', 'loose files last', 'shadow')]
    f = Figure('How the file system finds a file', 410, theme)
    f.heading('The first match wins', 'A mod is running and asks for who.txt. Places are searched from the top.')
    f.box(28, 200, 170, 60, 'cooltint', 8, 'cool')
    f.text(113, 226, 'who.txt', 16, weight=600, anchor='middle', mono=True)
    f.text(113, 246, 'asked for', 12, 'soft', anchor='middle')
    f.line([(198, 230), (236, 230), (236, 109), (268, 109)], 'cool', 2, True)
    for index, (path, note, kind) in enumerate(places):
        y = 88 + 43 * index
        hit = kind == 'found'
        f.box(274, y, 578, 35, 'tint' if hit else 'panel', 6, 'warm' if hit else None)
        f.text(290, y + 22, path, 14, weight=600 if hit else 400, mono=True)
        f.text(500, y + 22, note, 13, 'soft')
        state = {'found': 'found: this one is used', 'folder': 'not here', 'shadow': 'has one, never reached'}[kind]
        f.text(836, y + 22, state, 13, 'ink' if hit else 'soft', 600 if hit else 400, 'end')
    return f


def proof(theme):
    f = Figure("How the port is checked against id's code", 318, theme)
    f.heading('The original code is the judge', 'The same script of steps runs through both, and every row has to agree.')
    def card(x, y, width, name, notes, fill, stroke):
        f.box(x, y, width, 74, fill, 8, stroke)
        f.text(x + width / 2, y + 27, name, 15, weight=600, anchor='middle')
        for index, note in enumerate(notes):
            f.text(x + width / 2, y + 46 + 16 * index, note, 12, 'soft', anchor='middle')
    card(28, 154, 150, 'Script', ['steps to carry out', 'and game files to make'], 'panel', 'line')
    card(252, 94, 190, "id's C files", ['built for arm64,', 'with few, listed edits'], 'cooltint', 'cool')
    card(252, 214, 190, 'SwiftQuake3', ['the same steps', 'in Swift'], 'tint', 'warm')
    card(516, 94, 140, 'Pinned rows', ['kept in the', 'repository'], 'cooltint', 'cool')
    card(516, 214, 140, 'Rows', ['made by', 'each test run'], 'tint', 'warm')
    card(722, 154, 130, 'Equal?', ['one difference', 'fails the gate'], 'panel', 'line')
    for points, stroke in (([(178, 180), (214, 180), (214, 131), (246, 131)], 'cool'),
                           ([(178, 202), (214, 202), (214, 251), (246, 251)], 'warm'),
                           ([(442, 131), (510, 131)], 'cool'), ([(442, 251), (510, 251)], 'warm'),
                           ([(656, 131), (690, 131), (690, 180), (716, 180)], 'cool'),
                           ([(656, 251), (690, 251), (690, 202), (716, 202)], 'warm')):
        f.line(points, stroke, 2, True)
    return f


def actors(theme):
    lanes = [('Server', 'world, rules, bots', [(0, 250, 'game frame, in order'), (262, 170, "every client's snapshot")]),
             ('Client', 'input, HUD, prediction', [(90, 200, 'view of the world'), (302, 130, 'next view')]),
             ('Renderer', 'Metal 4', [(0, 80, 'frame 1'), (92, 198, 'frame 2'), (302, 260, 'frame 3')]),
             ('Audio', 'PHASE', [(130, 110, 'sounds'), (342, 110, 'sounds')])]
    f = Figure('The four actors the finished engine will run on', 350, theme)
    f.heading('Planned: four owners working at once',
              '1.32b could only move drawing to a second thread. Here all four overlap. Not to scale.')
    for index, (name, note, blocks) in enumerate(lanes):
        y = 92 + 56 * index
        f.box(28, y, 824, 46, 'panel', 8)
        f.text(44, y + 21, name, 15, weight=600)
        f.text(44, y + 37, note, 12, 'soft')
        for start, width, label in blocks:
            f.box(250 + start, y + 8, width, 30, 'cooltint' if index % 2 else 'tint', 5, 'cool' if index % 2 else 'warm')
            f.text(250 + start + width / 2, y + 28, label, 12, anchor='middle')
    f.line([(250, 326), (846, 326)], 'soft', 1, True)
    f.text(44, 330, 'Time', 13, 'soft')
    return f


def main():
    figures = dict(roadmap=roadmap, source=source, retail=retail, parity=parity, layers=layers, search=search,
                   proof=proof, actors=actors, **readme_history.FIGURES)
    for name, draw in figures.items():
        for theme in THEMES:
            (IMAGES / f'{name}-{theme}.svg').write_text(draw(theme).svg())
    rows = phases()
    print(f'phases closed: {sum(done == total for *_, done, total in rows)} of {len(rows)}')
    print(f'checklist: {sum(row[2] for row in rows)} of {sum(row[3] for row in rows)}')
    print(f'reference lines: {sum(capture_rows().values()):,}')
    for kind, folder in (('engine', 'Engine/Sources'), ('tests', 'Engine/Tests')):
        print(f'{kind}: {sum(len(f.read_text().splitlines()) for f in (ROOT / folder).rglob("*.swift")):,} lines of Swift')


if __name__ == '__main__':
    main()
