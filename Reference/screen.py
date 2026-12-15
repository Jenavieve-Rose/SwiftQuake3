# SPDX-License-Identifier: GPL-2.0-or-later
"""The reference screen for T9.6: ioquake3's client drawing the retail main menu (`ui.qvm`) in a window.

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
