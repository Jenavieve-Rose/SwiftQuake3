#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build id's own 1.32b C files for arm64 with a capture program, and replay the capture scripts.

ioquake3 differs from 1.32b in places Phase 1 must match (Reference/DIFFERENCES.md), and the id source
decides (design doc D-6). These files compile for arm64 with the few edits listed in EDITS, so for them
the oracle is id's code itself. id's tree is read, never written to.

Six programs are built. `idcapture` has no file system. `idcapture-files` adds id's files.c and unzip.c; it
runs each `files-*.script` in a private folder filled from the script's `pak` and `loose` steps.
`idcapture-assets` adds id's decoders and the JPEG library that came with them, for each `assets-*.script`.
`idcapture-collision` adds id's collision code, for the script that collision.py makes, and
`idcapture-virtual` its virtual machine, for the programs and the script that virtualmachine.py makes, and
`idcapture-network` its messages, channel, client and server, for the script that network.py makes.

Nothing built here is linked into, or copied into, the port.
"""
import ctypes
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile
import zlib

import collision
import network
import virtualmachine

HERE = Path(__file__).resolve().parent
ID_FILES = ['qcommon/cmd.c', 'qcommon/cvar.c', 'qcommon/common.c', 'qcommon/md4.c',
            'game/q_math.c', 'game/q_shared.c', 'client/cl_keys.c']
FILE_SYSTEM_FILES = ['qcommon/files.c', 'qcommon/unzip.c', 'unix/unix_shared.c']
# The capture program's own files include these, because what they need of them is static.
INCLUDED_FILES = ['renderer/tr_shader.c', 'renderer/tr_image.c', 'renderer/tr_model.c', 'renderer/tr_surface.c',
                  'renderer/tr_font.c', 'client/snd_mem.c']
# The decoding half of the Independent JPEG Group's library, as id changed it.
JPEG_FILES = [f'jpeg-6/{name}.c' for name in (
    'jcomapi', 'jdapimin', 'jdapistd', 'jdatasrc', 'jdcoefct', 'jdcolor', 'jddctmgr', 'jdhuff', 'jdinput', 'jdmainct',
    'jdmarker', 'jdmaster', 'jdpostct', 'jdsample', 'jerror', 'jidctflt', 'jmemmgr', 'jmemnobs', 'jutils')]
COLLISION_FILES = [f'qcommon/cm_{name}.c' for name in ('load', 'patch', 'polylib', 'test', 'trace')]
VIRTUAL_MACHINE_FILES = ['qcommon/vm.c', 'qcommon/vm_interpreted.c']
NETWORK_FILES = ['qcommon/msg.c', 'qcommon/huffman.c', 'qcommon/net_chan.c', 'client/cl_net_chan.c', 'client/cl_main.c',
                 'server/sv_net_chan.c', 'server/sv_main.c', 'server/sv_client.c']
HEADER_FOLDERS = ['server', 'qcommon', 'game', 'client', 'renderer', 'cgame', 'ui', 'botlib', 'unix', 'jpeg-6']
# The only edits made to the copies of id's files, each because arm64 clang would otherwise not do what
# id's shipped builds did (Reference/DIFFERENCES.md, "The id capture program").
EDITS = {
    # `long` was 32 bits on every machine id shipped for; on arm64 it is 64.
    'qcommon/md4.c': [('typedef unsigned long int UINT4;', 'typedef unsigned int UINT4;')],
    'game/q_math.c': [('\tlong i;', '\tint i;'), ('* ( long * ) &y', '* ( int * ) &y')],
    # Key-up commands print `time`, which this function never receives: it is the address of the C
    # library's time(), different in every run. The port passes the event's time, so the copy does too.
    'client/cl_keys.c': [
        ('void CL_AddKeyUpCommands( int key, char *kb ) {', 'void CL_AddKeyUpCommands( int key, char *kb, unsigned time ) {'),
        ('CL_AddKeyUpCommands( key, kb );', 'CL_AddKeyUpCommands( key, kb, time );'),
        ('qboolean\tanykeydown;', 'int\t\t\tanykeydown;'),
    ],
    'qcommon/files.c': [
        # The size of a pointer, which was 4 bytes.
        ('qsort( sorted, numfiles, 4, paksort );', 'qsort( sorted, numfiles, sizeof( sorted[0] ), paksort );'),
        # Without id's product file the game runs as the demo, which the port doesn't have.
        ('static void FS_SetRestrictions( void ) {\n\tsearchpath_t\t*path;',
         'static void FS_SetRestrictions( void ) {\n\tsearchpath_t\t*path;\n\treturn;'),
    ],
    'unix/unix_shared.c': [
        # The capture's own clock (host.c) is linked instead.
        ('int Sys_Milliseconds (void)', 'int Sq3_UnixMilliseconds (void)'),
    ],
    'qcommon/cm_trace.c': [('\tlong i;', '\tint i;'), ('* ( long * ) &y', '* ( int * ) &y')],
    # id refuses its own handle for a temporary capsule, so nothing could ever be traced against one.
    'qcommon/cm_load.c': [('if ( handle == BOX_MODEL_HANDLE ) {',
                           'if ( handle == BOX_MODEL_HANDLE || handle == CAPSULE_MODEL_HANDLE ) {')],
    # Where both triangles of a cell are flat, id reads the plane in front of its list: nearly always zeros, which
    # give no plane. The copy says so.
    'qcommon/cm_patch.c': [('\tswitch ( k ) {\n\tcase 0:\t// top border',
                            '\tif ( CM_GridPlane( gridPlanes, i, j, 0 ) == -1 ) {\n\t\treturn -1;\n\t}\n'
                            '\tswitch ( k ) {\n\tcase 0:\t// top border')],
    'qcommon/vm_interpreted.c': [
        # id leaves its operand stack uninitialised, and a program can read the first slot.
        ('int\t\tstack[MAX_STACK];', 'int\t\tstack[MAX_STACK] = { 0 };'),
        # id's interpreter writes the complement below the value and leaves the value on top. Its compiler, which the
        # game shipped with, replaces the value (vm_x86.c), and that is what the C compiler for these programs means.
        ('opStack[-1] = ~ ((unsigned)r0);', '*opStack = ~ ((unsigned)r0);'),
        # As on x86: arm64 gives the nearest number for a float that doesn't fit.
        ('(int) *(float *)opStack;', 'Sq3_Truncate( *(float *)opStack );'),
        ('#define\tMAX_STACK\t256\n', 'int Sq3_Truncate( float value );\n#define\tMAX_STACK\t256\n'),
    ],
    # The capture program's connection file needs the client's and the server's headers, which both include this one.
    'game/bg_public.h': [('#define\tGAME_VERSION', '#pragma once\n#define\tGAME_VERSION')],
    # The last byte of a compressed packet can be one id never wrote: whatever was on the stack. The copy says zero.
    'qcommon/huffman.c': [
        (f'byte\t\tseq[65536];\n\tbyte*\t\tbuffer;\n\thuff_t\t\thuff;\n\n\tsize = mbuf->cursize - offset;\n'
         f'\tbuffer = mbuf->data{join} offset;',
         f'byte\t\tseq[65536] = {{ 0 }};\n\tbyte*\t\tbuffer;\n\thuff_t\t\thuff;\n\n\tsize = mbuf->cursize - offset;\n'
         f'\tbuffer = mbuf->data{join} offset;') for join in (' +', '+ +')],
    # A count kept in a qboolean: signed, so clamped at zero, in the Windows build; unsigned for clang.
    'client/keys.h': [('extern\tqboolean\tanykeydown;', 'extern\tint\t\t\tanykeydown;')],
}
# id's C targets little-endian Linux without assembly; char is signed, as on every machine id shipped for.
COMPILE = ['xcrun', 'clang', '-arch', 'arm64', '-std=gnu89', '-w', '-O2', '-ffp-contract=off', '-fsigned-char',
           '-fno-strict-aliasing', '-DC_ONLY', '-D__linux__']

# Folder listings go through files.c of the capture program, which sorts them.
SORTED_LISTINGS = ['-Dopendir=Sq3_OpenFolder', '-Dreaddir=Sq3_ReadFolder', '-Dclosedir=Sq3_CloseFolder']

# id's hunk keeps addresses in an int, so the collision files allocate from the capture program's own. Its release
# builds had no assertions, and one of them fails for a capsule that grazes a sphere.
# The same for the virtual machine.
VIRTUAL_MACHINE_FLAGS = ['-DHunk_Alloc=Sq3_HunkAlloc']

COLLISION_FLAGS = ['-DHunk_Alloc=Sq3_HunkAlloc', '-DNDEBUG']

# What an error makes the client shut down isn't linked, so the capture program's own empty functions take their place.
CLIENT_FLAGS = ['-DCL_Shutdown=Sq3_ClientShutdown', '-DCL_Disconnect=Sq3_ClientDisconnect',
                '-DCL_FlushMemory=Sq3_ClientFlushMemory']


def id_source():
    """The id tree: SWIFTQUAKE3_ID_SOURCE, or Quake-III-Arena/code beside the SwiftQuake3 folder."""
    override = os.environ.get('SWIFTQUAKE3_ID_SOURCE')
    return Path(override).resolve() if override else HERE.parents[1] / 'Quake-III-Arena/code'


def stage_source(source, staged):
    """Copies the files the program needs and makes EDITS in the copies."""
    if not (source / 'qcommon/cmd.c').is_file():
        sys.exit(f'No id source at {source} (set SWIFTQUAKE3_ID_SOURCE).')
    shutil.rmtree(staged, ignore_errors=True)
    for folder in HEADER_FOLDERS:
        (staged / folder).mkdir(parents=True)
        for header in (source / folder).glob('*.h'):
            shutil.copy2(header, staged / folder / header.name)
    for name in ID_FILES + FILE_SYSTEM_FILES + INCLUDED_FILES + JPEG_FILES + COLLISION_FILES \
            + VIRTUAL_MACHINE_FILES + NETWORK_FILES + [name for name in EDITS if name.endswith('.h')]:
        text = (source / name).read_bytes()
        for old, new in EDITS.get(name, []):
            if text.count(old.encode()) != 1:
                sys.exit(f'{name}: expected exactly one "{old}"')
            text = text.replace(old.encode(), new.encode())
        (staged / name).write_bytes(text)


def symbols(objects, *flags):
    listing = subprocess.run(['xcrun', 'nm', '-j', *flags, *objects], check=True, capture_output=True, text=True)
    return {line for line in listing.stdout.split() if line.startswith('_')}


def write_stubs(objects, path):
    """Defines every engine function that is called but not linked; calling one stops the capture."""
    system = ctypes.CDLL(None)
    missing = sorted(name[1:] for name in symbols(objects, '-u') - symbols(objects, '-U')
                     if not hasattr(system, name[1:]))
    lines = ['#include <stdio.h>', '#include <stdlib.h>',
             'static void Unexpected( const char *name ) '
             '{ fprintf( stderr, "idcapture: unexpected call of %s\\n", name ); exit( 1 ); }']
    lines += [f'void {name}( void ) {{ Unexpected( "{name}" ); }}' for name in missing]
    path.write_text('\n'.join(lines) + '\n')


def link(program, sources, destination, staged, *flags):
    """Compiles and links one capture program, with stubs for what its files call but don't have."""
    objects = []
    for file in sources:
        output = destination / f'{program.name}-{file.stem}-{file.parent.name}.o'
        extra = (SORTED_LISTINGS if file.name == 'unix_shared.c' else
                 COLLISION_FLAGS if file.name.startswith('cm_') else
                 VIRTUAL_MACHINE_FLAGS if file.name.startswith('vm') else
                 CLIENT_FLAGS if file.name == 'cl_main.c' else [])
        subprocess.run([*COMPILE, *flags, *extra, '-I', staged, '-I', HERE / 'id', '-c', file, '-o', output], check=True)
        objects.append(output)
    stubs = destination / f'{program.name}-stubs.c'
    write_stubs(objects, stubs)
    subprocess.run([*COMPILE, *objects, stubs, '-o', program], check=True)


def build(destination=HERE / 'build/id'):
    """Builds the capture programs and returns the path of the first; the others add `-files`, `-assets`, `-collision`,
    `-virtual` or `-network`."""
    staged = destination / 'source'
    stage_source(id_source(), staged)
    engine = [staged / name for name in ID_FILES]
    files = engine + [staged / name for name in FILE_SYSTEM_FILES]
    decoders = sorted((HERE / 'id').glob('assets*.c'))
    own = ('collision.c', 'virtualmachine.c', 'network.c', 'network_connection.c')
    verbs = [file for file in sorted((HERE / 'id').glob('*.c')) if file not in decoders and file.name not in own]
    program = destination / 'idcapture'
    link(program, engine + [file for file in verbs if file.name != 'files.c'], destination, staged)
    link(destination / 'idcapture-files', files + verbs, destination, staged, '-DSQ3_FILE_SYSTEM')
    link(destination / 'idcapture-assets', files + verbs + decoders + [staged / name for name in JPEG_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_ASSETS')
    link(destination / 'idcapture-collision',
         files + verbs + [HERE / 'id/collision.c'] + [staged / name for name in COLLISION_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_COLLISION')
    link(destination / 'idcapture-virtual',
         files + verbs + [HERE / 'id/virtualmachine.c'] + [staged / name for name in VIRTUAL_MACHINE_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_VIRTUAL_MACHINE')
    link(destination / 'idcapture-network',
         files + verbs + [HERE / 'id/network.c', HERE / 'id/network_connection.c']
         + [staged / name for name in NETWORK_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_NETWORK')
    return program


def unescape(field):
    """The bytes a script's field stands for: a doubled backslash is one, and \\xNN any byte."""
    return re.sub(rb'\\(x([0-9a-fA-F]{2})|.)', lambda match: bytes.fromhex(match[2].decode()) if match[2] else match[1],
                  field.encode('latin-1'))


def contents(field):
    """The bytes a content field describes: `=text`, or `*count text` for the text repeated."""
    if field.startswith('*'):
        count, text = field[1:].split(' ', 1)
        return unescape(text) * int(count)
    return unescape(field[1:])


def fill_folder(script, folder):
    """Makes the archives (`pak`, path, then names and contents) and files (`loose`, path, content) of a script."""
    for line in script.read_text().splitlines():
        verb, *fields = line.split('\t')
        if verb not in ('pak', 'loose'):
            continue
        path = folder / fields[0]
        path.parent.mkdir(parents=True, exist_ok=True)
        if verb == 'loose':
            path.write_bytes(contents(fields[1]))
            continue
        with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as archive:
            for name, content in zip(fields[1::2], fields[2::2]):
                # zipfile turns a backslash into a slash only on Windows; a fixed date keeps runs alike.
                entry = zipfile.ZipInfo(unescape(name).decode('ascii'), (1999, 12, 2, 0, 0, 0))
                entry.compress_type = zipfile.ZIP_DEFLATED
                archive.writestr(entry, contents(content))


def capture(program, work):
    """Runs every capture and returns {fixture name: captured bytes}."""
    captured = {}
    made = []
    for name, module in (('collision', collision), ('virtual-machine', virtualmachine), ('network', network)):
        made.append(work / f'{name}.script')
        made[-1].write_text(module.script())
    runs = [('math.txt', ['math'])]
    runs += [(f'{script.stem}.txt', ['script', script]) for script in sorted((HERE / 'id/scripts').glob('*.script')) + made]
    for name, arguments in runs:
        output, folder, used = work / name, work, program
        if name.startswith(('files-', 'assets-', 'collision', 'virtual-', 'network')):
            folder, used = work / Path(name).stem, program.with_name(f'idcapture-{re.split("[-.]", name)[0]}')
            folder.mkdir()
            fill_folder(arguments[1], folder)
            if name.startswith('virtual-'):
                virtualmachine.write(folder / 'data/baseq3/vm')
        result = subprocess.run([used, *arguments, output], capture_output=True, text=True, timeout=60,
                                cwd=folder, env={**os.environ, 'HOME': str(work)})
        if result.returncode != 0:
            sys.exit(f'idcapture failed on {name}: {result.stderr.strip()} (status {result.returncode})')
        captured[name] = output.read_bytes()
    return captured | virtualmachine.programs()


RETAIL_VERBS = {'.tga': 'image', '.jpg': 'image', '.md3': 'model', '.skin': 'skin', '.wav': 'sound'}


def digest_row(kind, blocks):
    """A row with how many blocks of a kind there are, their size in bytes and the CRC-32 of all of them."""
    text = b''.join(blocks)
    return f'{kind}\t{len(blocks)}\t{len(text)}\t{zlib.crc32(text):08x}'.encode()


def without_messages(rows):
    """The rows of a step as one block, without what id printed, which is counted apart."""
    return b''.join(row + b'\n' for row in rows if not row.startswith((b'print\t', b'error\t')))


def capture_retail(program, archives, work):
    """Runs every asset of the owner's archives through id's decoders.

    Returns the whole trace, which holds names from the game's files and is never pinned, and the summary that
    is: for each kind of asset how many there are and a digest of what id made of them.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename.lower() for entry in contents.infolist() if entry.file_size}
    steps = [f'{RETAIL_VERBS[suffix]}\t{name}' for name in sorted(names)
             if (suffix := os.path.splitext(name)[1]) in RETAIL_VERBS]
    script, output = work / 'retail.script', work / 'retail-assets.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount', *steps, 'scripts',
                                 'materials']) + '\n')
    subprocess.run([program.with_name('idcapture-assets'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's code stopped on a retail file: {failed[0].decode()}")
    loading, materials = trace.split(b'\n> materials\n')
    kinds = {}
    for step in loading.split(b'\n> ')[3:-1]:
        rows = step.splitlines()
        kinds.setdefault(rows[0].split(b'\t')[0].decode(), []).append(without_messages(rows))
    # By name, because id's order is that of its one long text of all the scripts.
    definitions = {}
    for block in materials.removeprefix(b'name\t').split(b'\nname\t'):
        name, *rows = block.splitlines()
        definitions[name.lower()] = rows
    ordered = [definitions[name] for name in sorted(definitions)]
    kinds['material'] = [name + b'\n' + without_messages(definitions[name]) for name in sorted(definitions)]
    kinds['warning'] = [row + b'\n' for rows in ordered for row in rows if row.startswith(b'print\t')]
    return trace, b'\n'.join(digest_row(kind, blocks) for kind, blocks in sorted(kinds.items())) + b'\n'


def capture_retail_collision(program, archives, work):
    """Runs id's collision code over the owner's maps.

    Returns the whole trace, and a summary of it: a row with each step and the digest of what it wrote. A step that
    loads a map keeps its one row, which has the checksum that clients and servers compare.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename.lower() for entry in contents.infolist() if entry.filename.lower().endswith('.bsp')}
    script, output = work / 'retail.script', work / 'retail-collision.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *collision.retail_steps(sorted(names))]) + '\n')
    subprocess.run([program.with_name('idcapture-collision'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's code stopped on a retail map: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        if step.startswith(b'loadmap'):
            summary.append(b'\t'.join([step, *(row for row in rows if row.startswith(b'map\t'))]))
        else:
            summary.append(digest_row(step.decode(), [without_messages(rows)]))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_virtual_machine(program, archives, work):
    """Runs the retail modules in id's interpreter and returns the trace.

    It has only numbers: results, how many system calls there were, and checksums. Text that the game printed is
    left out.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-virtual-machine.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *virtualmachine.retail_steps()]) + '\n')
    subprocess.run([program.with_name('idcapture-virtual'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    blocks = output.read_bytes().removeprefix(b'> ').split(b'\n> ')[3:]
    rows = []
    for block in blocks:
        step, *made = block.splitlines()
        # An error's own text is the game's; that there was one is not.
        rows += [b'> ' + step, *(b'error' if b'ERROR: ' in row else row for row in made
                                 if not row.startswith(b'print\t') or b'ERROR: ' in row)]
    return b'\n'.join(rows) + b'\n'


def capture_retail_network(program, archives, work):
    """Reads the game state of a recording in the game's archives with id's code and returns the trace, which has
    sizes and checksums only."""
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-game-state.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *network.retail_steps()]) + '\n')
    subprocess.run([program.with_name('idcapture-network'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    blocks = output.read_bytes().removeprefix(b'> ').split(b'\n> ')[3:]
    trace = b'> ' + b'\n> '.join(blocks)
    if failed := re.findall(rb'^(?:fatal|error|print)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's code stopped on the recording: {failed[0].decode()}")
    return trace


if __name__ == '__main__':
    print(build())
