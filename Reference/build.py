#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build the ioquake3 comparison reference for arm64 (design doc 7.2, chunk 0.6).

The workspace's ioq3-main tree is checked against a pinned digest, copied, patched with
Reference/patches and built with CMake: the dedicated server and the client with the classic
renderergl1, both compiled with -ffp-contract=off so fused multiply-add cannot hide
floating-point differences (risk R1). The game modules are not built: the reference runs the
same retail QVM bytecode the port does.

ioquake3 is used for comparison only. Nothing built here is linked into, or copied into, the port.
"""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
SOURCE_DIGEST_FILE = HERE / 'ioq3-source.sha256'
SOURCE_PARTS = ['CMakeLists.txt', 'COPYING.txt', 'cmake', 'code', 'misc']
REFERENCE_VERSION = '1.36_sq3-reference'
CMAKE_OPTIONS = {
    'CMAKE_BUILD_TYPE': 'Release',
    'CMAKE_C_FLAGS': '-ffp-contract=off',
    'PRODUCT_VERSION': REFERENCE_VERSION,
    'BUILD_RENDERER_GL2': 'OFF',     # the classic renderer is the one closest to 1.32b
    'USE_RENDERER_DLOPEN': 'OFF',    # renderergl1 linked into the client
    'BUILD_GAME_LIBRARIES': 'OFF',   # run the retail QVMs, as the port does
    'BUILD_GAME_QVMS': 'OFF',
    'BUILD_MACOS_APP': 'OFF',
    # The SDL2 binary bundled with ioquake3 is a downloaded, unsigned library that macOS will not
    # load; link the client against the SDL2 installed on this Mac (Homebrew) instead.
    'USE_INTERNAL_SDL': 'OFF',
    'USE_OPENAL': 'OFF',
    'USE_HTTP': 'OFF',
    'USE_CODEC_VORBIS': 'OFF',
    'USE_CODEC_OPUS': 'OFF',
    'USE_VOIP': 'OFF',
    'USE_MUMBLE': 'OFF',
}
FUSED_MULTIPLY_ADD = ('fmadd', 'fmsub', 'fnmadd', 'fnmsub')


def ioquake3_source():
    """The ioquake3 tree: SWIFTQUAKE3_IOQ3_SOURCE, or ioq3-main beside the SwiftQuake3 folder."""
    override = os.environ.get('SWIFTQUAKE3_IOQ3_SOURCE')
    return Path(override).resolve() if override else HERE.parents[1] / 'ioq3-main'


def source_files(source):
    for part in SOURCE_PARTS:
        root = source / part
        files = [root] if root.is_file() else sorted(path for path in root.rglob('*') if path.is_file())
        yield from (path for path in files if path.name != '.DS_Store')


def source_digest(source):
    """One SHA-256 over the path and contents of every file the build reads."""
    digest = hashlib.sha256()
    for path in source_files(source):
        digest.update(path.relative_to(source).as_posix().encode())
        digest.update(b'\0')
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def check_source(source):
    """Fixtures are only reproducible from the exact tree they were captured from."""
    if not (source / 'CMakeLists.txt').is_file():
        sys.exit(f'No ioquake3 source at {source} (set SWIFTQUAKE3_IOQ3_SOURCE).')
    pinned = SOURCE_DIGEST_FILE.read_text().split()[0]
    actual = source_digest(source)
    if actual != pinned:
        sys.exit(f'{source} does not match the pinned reference source.\n'
                 f'  pinned {pinned}\n  found  {actual}\n'
                 'Restore the tree, or re-pin with "build.py --pin-source" and re-capture every fixture.')


def stage_source(source, staged):
    """Copies the build inputs, adds the capture code and applies the patches."""
    shutil.rmtree(staged, ignore_errors=True)
    staged.mkdir(parents=True)
    for part in SOURCE_PARTS:
        if (source / part).is_dir():
            shutil.copytree(source / part, staged / part)
        else:
            shutil.copy2(source / part, staged / part)
    for capture_file in sorted((HERE / 'capture').iterdir()):
        shutil.copy2(capture_file, staged / 'code/qcommon' / capture_file.name)
    for patch in sorted((HERE / 'patches').glob('*.patch')):
        subprocess.run(['patch', '-s', '-p1', '-i', patch], cwd=staged, check=True)


def assert_no_fused_multiply_add(binary):
    """-ffp-contract=off must hold for every object in the binary (risk R1)."""
    listing = subprocess.run(['xcrun', 'otool', '-tV', binary], check=True, capture_output=True, text=True).stdout
    fused = [line for line in listing.splitlines()
             if any(f'\t{name}\t' in line for name in FUSED_MULTIPLY_ADD)]
    if fused:
        sys.exit(f'{binary.name} contains {len(fused)} fused multiply-add instructions, e.g.\n  {fused[0]}')


# The OpenAL variant (sq3_openal, design doc 12.9) differs only in its sound back end: ioquake3's own default,
# loading the Mac's OpenAL framework at run time. It builds into its own folder so the other captures keep theirs.
OPENAL_OPTIONS = {'USE_OPENAL': 'ON', 'USE_OPENAL_DLOPEN': 'ON'}


def build(destination=HERE / 'build', openal=False):
    """Builds the reference and returns the paths of its server and client; with `openal`, the OpenAL variant."""
    source = ioquake3_source()
    check_source(source)
    staged, tree = destination / 'source', destination / 'cmake'
    stage_source(source, staged)
    shutil.rmtree(tree, ignore_errors=True)
    chosen = {**CMAKE_OPTIONS, **(OPENAL_OPTIONS if openal else {})}
    options = [f'-D{name}={value}' for name, value in chosen.items()]
    subprocess.run(['cmake', '-S', staged, '-B', tree, *options],
                   check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['cmake', '--build', tree, '--parallel'], check=True, stdout=subprocess.DEVNULL)

    binaries = {name: tree / 'Release' / name for name in ('ioq3ded', 'ioquake3')}
    for binary in binaries.values():
        architectures = subprocess.run(['lipo', '-archs', binary], check=True, capture_output=True, text=True)
        if architectures.stdout.split() != ['arm64']:
            sys.exit(f'{binary.name} is not an arm64-only binary: {architectures.stdout.strip()}')
        assert_no_fused_multiply_add(binary)
    return binaries


if __name__ == '__main__':
    if sys.argv[1:] == ['--pin-source']:
        SOURCE_DIGEST_FILE.write_text(f'{source_digest(ioquake3_source())}  ioq3-main ({", ".join(SOURCE_PARTS)})\n')
        print(SOURCE_DIGEST_FILE.read_text().strip())
    else:
        for built in build().values():
            print(built)
