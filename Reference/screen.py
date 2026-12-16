# SPDX-License-Identifier: GPL-2.0-or-later
"""The reference screens: ioquake3's client drawing the retail main menu (`ui.qvm`, T9.6), the world of `q3dm1`
from named viewpoints (`sq3_view`, T10.5), and T11.5's probes of skies, fog, mirrors, portals and rails with the
entities `sq3_entity` gives them, in a window.

The screenshot is made from the retail art, so it is never pinned or committed: it goes to Reference/captures,
which is git-ignored, with the time it was drawn at. The Metal renderer's test (MainMenuProbeTests.swift) draws the
same menu at that time and compares, leaving out the banner's rectangle, which is a 3D model (doc ledger: re-run on
the whole screen at Phase 11's gate).

The run is not repeatable to the millisecond: the first frames take what the clock gives before `com_fixedtime`
holds each later one to 16 ms. `sq3_realtime` writes the time of the frame the screenshot reads back, so every
capture carries its own pinned time.

Settings that make the reference draw what id's 1.32b draws at its defaults, or what the port draws until
chunk 10.7's final pass:
- 640 × 480 in a window, the menu's own resolution, so no scaling is involved.
- `r_ignorehwgamma 1`: no display gamma and no overbright bits ("software w/ 0 overbright bits"); the port's
  test turns overbright off to match.
- `r_textureMode GL_LINEAR_MIPMAP_NEAREST`: id's default, which ioquake3 changed.
- `in_mouse 0`: the menu's cursor stays where the menu puts it.
- `com_introplayed 1`: no intro film first.

The menu checks the CD key, as id's does; ioquake3 resets `ui_cdkeychecked` (read-only) to 0, so the owner's own
`q3key` is linked beside the archives. It is read by the reference only; nothing written keeps it.
"""
import math
import os
from pathlib import Path
import subprocess
import tempfile

WIDTH, HEIGHT = 640, 480
# Frames the menu runs before the screenshot: enough for every image to be loaded and the menu drawn.
FRAMES = 120
SETTINGS = [
    ('net_enabled', '0'), ('com_introplayed', '1'), ('r_mode', '-1'), ('r_customwidth', str(WIDTH)),
    ('r_customheight', str(HEIGHT)), ('r_fullscreen', '0'), ('r_ignorehwgamma', '1'),
    ('r_textureMode', 'GL_LINEAR_MIPMAP_NEAREST'), ('in_mouse', '0'), ('com_fixedtime', '16'), ('com_maxfps', '0'),
    ('r_swapInterval', '0'),
]


def capture_menu(client, base_game, archives, captures):
    """Runs the client once and writes main-menu.tga and main-menu.txt into `captures`; returns the log."""
    with tempfile.TemporaryDirectory(prefix='sq3-menu-') as work:
        work = Path(work)
        base_path, home_path = work / 'base', work / 'home'
        (base_path / 'baseq3').mkdir(parents=True)
        home_path.mkdir()
        for archive in archives:
            (base_path / 'baseq3' / archive).symlink_to((base_game / archive).resolve())
        if (base_game / 'q3key').is_file():
            (base_path / 'baseq3' / 'q3key').symlink_to((base_game / 'q3key').resolve())
        arguments = ['+set', 'fs_basepath', base_path, '+set', 'fs_homepath', home_path]
        for name, value in SETTINGS:
            arguments += ['+set', name, value]
        arguments += ['+wait', str(FRAMES), '+sq3_realtime', work / 'realtime.txt', '+screenshot', 'main-menu',
                      '+wait', '5', '+quit']
        environment = {name: value for name, value in os.environ.items() if not name.startswith('SQ3_')}
        result = subprocess.run([client, *arguments], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                errors='replace', env=environment, timeout=120)
        log = result.stdout + result.stderr
        shot = home_path / 'baseq3/screenshots/main-menu.tga'
        if result.returncode != 0 or not shot.is_file():
            raise SystemExit(f'The menu capture failed (status {result.returncode}):\n{log[-2000:]}')
        captures.mkdir(exist_ok=True)
        (captures / 'main-menu.tga').write_bytes(shot.read_bytes())
        realtime = int((work / 'realtime.txt').read_text())
        (captures / 'main-menu.txt').write_text(
            f'realtime\t{realtime}\nwidth\t{WIDTH}\nheight\t{HEIGHT}\n'
            + ''.join(f'{name}\t{value}\n' for name, value in SETTINGS))
        return log


# T10.5's viewpoints on q3dm1: its intermission point and its six deathmatch spawn points, at eye height, looking
# the way each faces and a little down. Fields: name, x, y, z, pitch, yaw.
VIEWPOINTS = [
    ('intermission', 668, 2304, 128, 10, 270),
    ('spawn-1', 216, 1328, 50, 5, 0),
    ('spawn-2', 212, 2360, 82, 5, 315),
    ('spawn-3', 1052, 1432, 50, 5, 135),
    ('spawn-4', 416, 824, 10, 5, 315),
    ('spawn-5', 1024, 1000, 50, 5, 90),
    ('spawn-6', 936, 824, 10, 5, 225),
]

# The view's fields of view and time: 90 degrees across a 4:3 screen, and 10 seconds into the map, which every
# waving and scrolling stage sees alike.
VIEW_FOV, VIEW_TIME = (90, 73.739792), 10000

# Settings on top of SETTINGS for the views: the sky is cleared to black (`r_fastsky`), as the port draws it until
# Phase 11, and the map is loaded with cheats so it runs without a game in front.
VIEW_SETTINGS = [('r_fastsky', '1'), ('sv_pure', '0'), ('bot_enable', '0')]


def capture_views(client, base_game, archives, captures):
    """Loads q3dm1 in the client and writes view-<name>.tga for each viewpoint, and views.txt, into `captures`;
    returns the log."""
    with tempfile.TemporaryDirectory(prefix='sq3-views-') as work:
        work = Path(work)
        base_path, home_path = work / 'base', work / 'home'
        (base_path / 'baseq3').mkdir(parents=True)
        home_path.mkdir()
        for archive in archives:
            (base_path / 'baseq3' / archive).symlink_to((base_game / archive).resolve())
        if (base_game / 'q3key').is_file():
            (base_path / 'baseq3' / 'q3key').symlink_to((base_game / 'q3key').resolve())
        # The client keeps only 32 of the command line's commands (MAX_CONSOLE_LINES), so the views are a script.
        (home_path / 'baseq3').mkdir()
        (home_path / 'baseq3/sq3-views.cfg').write_text(
            ''.join(f'sq3_view {x} {y} {z} {pitch} {yaw} {VIEW_FOV[0]} {VIEW_FOV[1]} {VIEW_TIME} view-{name}\nwait 5\n'
                    for name, x, y, z, pitch, yaw in VIEWPOINTS) + 'quit\n')
        arguments = ['+set', 'fs_basepath', base_path, '+set', 'fs_homepath', home_path]
        for name, value in SETTINGS + VIEW_SETTINGS:
            arguments += ['+set', name, value]
        arguments += ['+devmap', 'q3dm1', '+wait', str(FRAMES), '+exec', 'sq3-views.cfg']
        environment = {name: value for name, value in os.environ.items() if not name.startswith('SQ3_')}
        result = subprocess.run([client, *arguments], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                errors='replace', env=environment, timeout=300)
        log = result.stdout + result.stderr
        captures.mkdir(exist_ok=True)
        for name, *_ in VIEWPOINTS:
            shot = home_path / f'baseq3/screenshots/view-{name}.tga'
            if result.returncode != 0 or not shot.is_file():
                raise SystemExit(f'The view capture failed (status {result.returncode}):\n{log[-2000:]}')
            (captures / f'view-{name}.tga').write_bytes(shot.read_bytes())
        (captures / 'views.txt').write_text(
            f'width\t{WIDTH}\nheight\t{HEIGHT}\nfov\t{VIEW_FOV[0]}\t{VIEW_FOV[1]}\ntime\t{VIEW_TIME}\n'
            + ''.join(f'view\t{name}\t{x}\t{y}\t{z}\t{pitch}\t{yaw}\n' for name, x, y, z, pitch, yaw in VIEWPOINTS)
            + ''.join(f'{name}\t{value}\n' for name, value in SETTINGS + VIEW_SETTINGS))
        return log


def perpendicular(vector):
    """Returns PerpendicularVector (q_math.c) of a unit vector: the axis least in line with it, projected onto its
    plane and normalised."""
    position = min(range(3), key=lambda index: abs(vector[index]))
    axis = [1.0 if index == position else 0.0 for index in range(3)]
    scale = sum(a * b for a, b in zip(axis, vector)) / sum(a * a for a in vector)
    projected = [a - scale * b for a, b in zip(axis, vector)]
    length = sum(a * a for a in projected) ** 0.5
    return [a / length for a in projected]


def cross(a, b):
    """Returns the cross product of two vectors."""
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def portal_entity(origin, camera=None, target=None, swings=True, roll=0):
    """Returns the fields of the RT_PORTALSURFACE entity the client game makes from a misc_portal_surface
    (`CG_Portal`, cg_ents.c, from `locateCamera`, g_misc.c): a mirror without a camera, else a window onto the
    camera, looking at its target. A camera that swings has an old frame of 1; `roll` is the camera's roll."""
    if camera is None:
        return [7, *origin, *origin, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '-', 0, 0, 0, 0, 0, 0, 0]
    offset = [t - c for t, c in zip(target, camera)]
    length = sum(a * a for a in offset) ** 0.5
    forward = [a / length for a in offset]
    left = [-a for a in perpendicular(forward)]
    up = cross(forward, left)
    # skinNum = clientNum / 256 * 360, with clientNum = roll / 360 * 256 as an integer.
    skin = int(int(roll / 360 * 256) / 256 * 360)
    return [7, *origin, *camera, *forward, *left, *up, 0, 1 if swings else 0, skin, '-', 0, 0, 0, 0, 0, 0, 0]


def model_entities(names, origin, yaw):
    """Returns model entities at one place, turned `yaw` degrees, at their first frame, as a player's legs and
    torso."""
    angle = math.radians(yaw)
    forward, left = [math.cos(angle), math.sin(angle), 0], [-math.sin(angle), math.cos(angle), 0]
    return [[0, *origin, *origin, *forward, *left, 0, 0, 1, 0, 0, 0, name, 0, 0, 0, 0, 0, 0, 0] for name in names]


def rail_entities(start, end, colour):
    """Returns a rail's core and rings (`CG_RailTrail`, cg_weapons.c), from `start` to `end` in `colour`."""
    return [[kind, *start, *end, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, shader, *colour, 255, 0, 0, 0]
            for kind, shader in ((4, 'railCore'), (5, 'railDisc'))]


# T11.5's probes: the sky's clouds on q3dm1, fog on q3tourney2, q3dm0's mirror and camera portal (both portal
# entities in each, as the game sends them), and a rail on q3dm1; and 11.6's volume shadow of Sarge on q3dm1. Fields: name, map, x, y, z, pitch, yaw, entities.
Q3DM0_PORTALS = [portal_entity((-1152, -1316, 56)),
                 portal_entity((-1152, -1816, 48), camera=(188, -376, 72), target=(188, -296, 68), roll=180)]
PROBES = [
    ('sky', 'q3dm1', 668, 2304, 128, -35, 270, []),
    ('fog', 'q3tourney2', -64, -600, 240, 20, 90, []),
    ('mirror', 'q3dm0', -1154, -1180, 60, 0, 270, Q3DM0_PORTALS),
    ('portal', 'q3dm0', -1152, -1700, 60, 0, 270, Q3DM0_PORTALS),
    ('rail', 'q3dm1', 216, 1328, 50, 5, 0, rail_entities((300, 1290, 40), (560, 1420, 60), (255, 64, 32))),
    ('shadow', 'q3dm1', 216, 1328, 70, 20, 0,
     model_entities(['models/players/sarge/lower.md3', 'models/players/sarge/upper.md3'], (330, 1328, 24), 180)),
]

# Cvars a probe sets for its own view only: the shadow probe's volume shadows (11.6).
PROBE_CVARS = {'shadow': [('cg_shadows', '2')]}

# Settings on top of SETTINGS for the probes: the sky is drawn, which portals need.
PROBE_SETTINGS = [('r_fastsky', '0'), ('sv_pure', '0'), ('bot_enable', '0')]


def entity_text(fields):
    """Returns an entity's fields as words, numbers with up to nine significant digits."""
    return ' '.join(field if isinstance(field, str) else f'{field:.9g}' for field in fields)


def capture_probes(client, base_game, archives, captures):
    """Loads each probe's map in the client and writes probe-<name>.tga for each, and probes.txt, into `captures`;
    returns the log."""
    with tempfile.TemporaryDirectory(prefix='sq3-probes-') as work:
        work = Path(work)
        base_path, home_path = work / 'base', work / 'home'
        (base_path / 'baseq3').mkdir(parents=True)
        (home_path / 'baseq3').mkdir(parents=True)
        for archive in archives:
            (base_path / 'baseq3' / archive).symlink_to((base_game / archive).resolve())
        if (base_game / 'q3key').is_file():
            (base_path / 'baseq3' / 'q3key').symlink_to((base_game / 'q3key').resolve())
        script = ''
        loaded = None
        for name, level, x, y, z, pitch, yaw, entities in PROBES:
            if level != loaded:
                script += f'devmap {level}\nwait {FRAMES}\n'
                loaded = level
            script += ''.join(f'sq3_entity {entity_text(entity)}\n' for entity in entities)
            script += ''.join(f'{setting} {value}\n' for setting, value in PROBE_CVARS.get(name, []))
            script += f'sq3_view {x} {y} {z} {pitch} {yaw} {VIEW_FOV[0]} {VIEW_FOV[1]} {VIEW_TIME} probe-{name}\nwait 5\n'
            script += ''.join(f'reset {setting}\n' for setting, _ in PROBE_CVARS.get(name, []))
        (home_path / 'baseq3/sq3-probes.cfg').write_text(script + 'quit\n')
        arguments = ['+set', 'fs_basepath', base_path, '+set', 'fs_homepath', home_path]
        for setting, value in SETTINGS + PROBE_SETTINGS:
            arguments += ['+set', setting, value]
        arguments += ['+exec', 'sq3-probes.cfg']
        environment = {key: value for key, value in os.environ.items() if not key.startswith('SQ3_')}
        result = subprocess.run([client, *arguments], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                errors='replace', env=environment, timeout=600)
        log = result.stdout + result.stderr
        captures.mkdir(exist_ok=True)
        for name, *_ in PROBES:
            shot = home_path / f'baseq3/screenshots/probe-{name}.tga'
            if result.returncode != 0 or not shot.is_file():
                raise SystemExit(f'The probe capture failed (status {result.returncode}):\n{log[-2000:]}')
            (captures / f'probe-{name}.tga').write_bytes(shot.read_bytes())
        (captures / 'probes.txt').write_text(
            f'width\t{WIDTH}\nheight\t{HEIGHT}\nfov\t{VIEW_FOV[0]}\t{VIEW_FOV[1]}\ntime\t{VIEW_TIME}\n'
            + ''.join(f'probe\t{name}\tmaps/{level}.bsp\t{x}\t{y}\t{z}\t{pitch}\t{yaw}\n'
                      + ''.join(f'entity\t{name}\t' + entity_text(entity).replace(' ', '\t') + '\n'
                                for entity in entities)
                      + ''.join(f'cvar\t{name}\t{setting}\t{value}\n' for setting, value in PROBE_CVARS.get(name, []))
                      for name, level, x, y, z, pitch, yaw, entities in PROBES)
            + ''.join(f'{setting}\t{value}\n' for setting, value in SETTINGS + PROBE_SETTINGS))
        return log
