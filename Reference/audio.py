# SPDX-License-Identifier: GPL-2.0-or-later
"""The OpenAL reference (design doc 12.9, T12.9): ioquake3's client playing `four.dm_68` as a timedemo through its
OpenAL back end, with `sq3_openal` (`capture/sq3_openal.c`, `patches/03-openal-capture.patch`) writing every sound
call the client made and, after each update, the listener and every source as ioquake3 handed them to OpenAL.

ioquake3 is the reference for spatial sound only (doc D-12): where to place each sound, how it fades and how fast it
moves. The run is not repeatable as a whole: ioquake3 frees a source when OpenAL says it has stopped, on the audio
device's clock, while a timedemo reads a message a frame as fast as the Mac draws. So the capture goes to
Reference/captures, is never pinned, and the port's test (OpenALPlacementTests.swift) compares only what the calls
decide: each playing source's position, velocity, gain and relative flag in each frame.

The client opens a window, as the screen captures do, and plays through the Mac's own OpenAL framework.
"""
import os
from pathlib import Path
import subprocess
import tempfile

import screen

# The client's settings: the screen captures' window, and every sound setting at ioquake3's defaults but the
# effects' volume, which is 1.32b's default (`s_volume` 0.8), named so the capture records them.
SETTINGS = [
    ('net_enabled', '0'), ('com_introplayed', '1'), ('r_mode', '-1'), ('r_customwidth', str(screen.WIDTH)),
    ('r_customheight', str(screen.HEIGHT)), ('r_fullscreen', '0'), ('in_mouse', '0'), ('com_maxfps', '0'),
    ('r_swapInterval', '0'), ('s_useOpenAL', '1'), ('s_volume', '0.8'), ('s_doppler', '1'),
    # ioquake3's distance settings, at their defaults, written into the capture for the port's test to read.
    ('s_alGain', '1'), ('s_alMinDistance', '120'), ('s_alRolloff', '2'), ('s_alMaxDistance', '1024'),
    ('s_alGraceDistance', '512'), ('s_alDopplerFactor', '1'), ('s_alDopplerSpeed', '9000'),
]

# Frames the client waits after starting the demo before it closes the capture: more than the recording's
# messages, so the timedemo has ended first.
DEMO_FRAMES = 1500


def capture_openal(client, base_game, archives, captures):
    """Runs the OpenAL client on the recording and writes openal.txt into `captures`; returns the log."""
    with tempfile.TemporaryDirectory(prefix='sq3-openal-') as work:
        work = Path(work)
        base_path, home_path = work / 'base', work / 'home'
        (base_path / 'baseq3').mkdir(parents=True)
        (home_path / 'baseq3').mkdir(parents=True)
        for archive in archives:
            (base_path / 'baseq3' / archive).symlink_to((base_game / archive).resolve())
        if (base_game / 'q3key').is_file():
            (base_path / 'baseq3' / 'q3key').symlink_to((base_game / 'q3key').resolve())
        trace = work / 'openal.txt'
        (home_path / 'baseq3/sq3-openal.cfg').write_text(
            f'timedemo 1\nsq3_openal {trace}\ndemo four\nwait {DEMO_FRAMES}\nsq3_openal\nquit\n')
        arguments = ['+set', 'fs_basepath', base_path, '+set', 'fs_homepath', home_path]
        for name, value in SETTINGS:
            arguments += ['+set', name, value]
        arguments += ['+exec', 'sq3-openal.cfg']
        environment = {name: value for name, value in os.environ.items() if not name.startswith('SQ3_')}
        result = subprocess.run([client, *arguments], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                errors='replace', env=environment, timeout=300)
        log = result.stdout + result.stderr
        if result.returncode != 0 or not trace.is_file() or 'Initializing Sound' not in log:
            raise SystemExit(f'The OpenAL capture failed (status {result.returncode}):\n{log[-2000:]}')
        captures.mkdir(exist_ok=True)
        text = trace.read_text()
        (captures / 'openal.txt').write_text(
            ''.join(f'setting\t{name}\t{value}\n' for name, value in SETTINGS) + text)
        return log
