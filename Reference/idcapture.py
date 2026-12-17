#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build id's own 1.32b C files for arm64 with a capture program, and replay the capture scripts.

ioquake3 differs from 1.32b in places Phase 1 must match (Reference/DIFFERENCES.md), and the id source
decides (design doc D-6). These files compile for arm64 with the few edits listed in EDITS, so for them
the oracle is id's code itself. id's tree is read, never written to.

Eight programs are built. `idcapture` has no file system. `idcapture-files` adds id's files.c and unzip.c; it
runs each `files-*.script` in a private folder filled from the script's `pak` and `loose` steps.
`idcapture-assets` adds id's decoders and the JPEG library that came with them, for each `assets-*.script`.
`idcapture-collision` adds id's collision code, for the script that collision.py makes, and
`idcapture-virtual` its virtual machine, for the programs and the script that virtualmachine.py makes, and
`idcapture-network` its messages, channel, client and server, for the script that network.py makes.
`idcapture-world` has the collision code and the server's entities, for the script that world.py makes, and
`idcapture-server` the whole server with id's interpreter, which spawns the retail maps with the retail game module.
`idcapture-movement` has the collision code and the game's shared movement and item rules, staged by qvmfloat.py to
do their arithmetic as the retail bytecode does, for the script that movement.py makes, and the bytecode's own C
library (bg_lib.c), for the script that library.py makes.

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

import aas
import aasmove
import aasroute
import bots_ai
import bots_chat
import bots_goals
import bots_match
import client
import collision
import library
import movement
import network
import qvmfloat
import render
import roq
import server
import virtualmachine
import world

HERE = Path(__file__).resolve().parent
ID_FILES = ['qcommon/cmd.c', 'qcommon/cvar.c', 'qcommon/common.c', 'qcommon/md4.c',
            'game/q_math.c', 'game/q_shared.c', 'client/cl_keys.c']
FILE_SYSTEM_FILES = ['qcommon/files.c', 'qcommon/unzip.c', 'unix/unix_shared.c']
# The capture program's own files include these, because what they need of them is static.
INCLUDED_FILES = ['renderer/tr_shader.c', 'renderer/tr_image.c', 'renderer/tr_model.c', 'renderer/tr_surface.c',
                  'renderer/tr_font.c', 'renderer/tr_noise.c', 'renderer/tr_shade_calc.c', 'renderer/tr_shade.c',
                  'renderer/tr_bsp.c', 'renderer/tr_curve.c', 'renderer/tr_world.c', 'renderer/tr_light.c', 'renderer/tr_mesh.c',
                  'renderer/tr_shadows.c', 'renderer/tr_sky.c', 'renderer/tr_marks.c', 'renderer/tr_flares.c',
                  'renderer/tr_main.c', 'renderer/tr_scene.c', 'client/snd_mem.c', 'client/snd_dma.c', 'client/cl_cin.c']
# The decoding half of the Independent JPEG Group's library, as id changed it.
JPEG_FILES = [f'jpeg-6/{name}.c' for name in (
    'jcomapi', 'jdapimin', 'jdapistd', 'jdatasrc', 'jdcoefct', 'jdcolor', 'jddctmgr', 'jdhuff', 'jdinput', 'jdmainct',
    'jdmarker', 'jdmaster', 'jdpostct', 'jdsample', 'jerror', 'jidctflt', 'jmemmgr', 'jmemnobs', 'jutils')]
COLLISION_FILES = [f'qcommon/cm_{name}.c' for name in ('load', 'patch', 'polylib', 'test', 'trace')]
VIRTUAL_MACHINE_FILES = ['qcommon/vm.c', 'qcommon/vm_interpreted.c']
NETWORK_FILES = ['qcommon/msg.c', 'qcommon/huffman.c', 'qcommon/net_chan.c', 'client/cl_net_chan.c', 'client/cl_main.c',
                 'server/sv_net_chan.c', 'server/sv_main.c', 'server/sv_client.c']
WORLD_FILES = ['server/sv_world.c', 'server/sv_game.c']
# id's bot library, all of it: it reaches the engine only through botlib_import_t, which bots.c gives it.
BOTLIB_FILES = [f'botlib/{name}.c' for name in (
    'be_aas_bspq3', 'be_aas_cluster', 'be_aas_debug', 'be_aas_entity', 'be_aas_file', 'be_aas_main', 'be_aas_move',
    'be_aas_optimize', 'be_aas_reach', 'be_aas_route', 'be_aas_routealt', 'be_aas_sample', 'be_ai_char', 'be_ai_chat',
    'be_ai_gen', 'be_ai_goal', 'be_ai_move', 'be_ai_weap', 'be_ai_weight', 'be_ea', 'be_interface', 'l_crc', 'l_libvar',
    'l_log', 'l_memory', 'l_precomp', 'l_script', 'l_struct')]
SERVER_FILES = ['server/sv_init.c', 'server/sv_snapshot.c', 'server/sv_ccmds.c']
# The server's side of the bot library, for the match of bots (server_bots.c).
BOT_SERVER_FILES = ['server/sv_bot.c']
# The client of the client capture: everything but sound, cinematics and the renderer, which the capture records.
CLIENT_FILES = [f'client/cl_{name}.c' for name in ('main', 'parse', 'input', 'cgame', 'ui', 'console', 'scrn',
                                                    'net_chan')]
HEADER_FOLDERS = ['server', 'qcommon', 'game', 'client', 'renderer', 'cgame', 'ui', 'botlib', 'unix', 'jpeg-6']
# The only edits made to the copies of id's files, each because arm64 clang would otherwise not do what
# id's shipped builds did (Reference/DIFFERENCES.md, "The id capture program").
# Put into the bot library's script files after their includes: Windows's conversion of a double to an unsigned
# long, and `long` as the 32 bits it was there.
BOT_WINDOWS_LONG = ('static unsigned int Sq3_WindowsUnsignedLong(double value) {\n'
                    '\tif (!(value >= -9223372036854775808.0 && value < 9223372036854775808.0)) return 0;\n'
                    '\treturn (unsigned int)(long long)value;\n}\n#define long\n')
EDITS = {
    # A fog without a visible side leaves fogDepthVector unset and then reads it: id meant every point to be
    # inside ("non-surface fog always has eye inside"), which a zero vector gives.
    'renderer/tr_shade_calc.c': [('vec4_t\t\tfogDistanceVector, fogDepthVector;',
                                  'vec4_t\t\tfogDistanceVector, fogDepthVector = { 0, 0, 0, 0 };')],
    # `long` was 32 bits on every machine id shipped for; on arm64 it is 64.
    'qcommon/md4.c': [('typedef unsigned long int UINT4;', 'typedef unsigned int UINT4;')],
    'game/q_math.c': [('\tlong i;', '\tint i;'), ('* ( long * ) &y', '* ( int * ) &y')],
    # A drawSurf_t is a sort key and a pointer: 8 bytes on id's machines, 16 on arm64, where the macro's two ints swap
    # only half of each.
    'renderer/tr_main.c': [
        ('#define\tSWAP_DRAW_SURF(a,b) temp=((int *)a)[0];((int *)a)[0]=((int *)b)[0];((int *)b)[0]=temp; '
         'temp=((int *)a)[1];((int *)a)[1]=((int *)b)[1];((int *)b)[1]=temp;',
         '#define\tSWAP_DRAW_SURF(a,b) { drawSurf_t swapped = *(drawSurf_t *)(a); '
         '*(drawSurf_t *)(a) = *(drawSurf_t *)(b); *(drawSurf_t *)(b) = swapped; temp = 0; }'),
        ('if ( sizeof(drawSurf_t) != 8 ) {', 'if ( sizeof(drawSurf_t) != 2 * sizeof(void *) ) {'),
    ],
    # Key-up commands print `time`, which this function never receives: it is the address of the C
    # library's time(), different in every run. The port passes the event's time, so the copy does too.
    'client/cl_keys.c': [
        ('void CL_AddKeyUpCommands( int key, char *kb ) {', 'void CL_AddKeyUpCommands( int key, char *kb, unsigned time ) {'),
        ('CL_AddKeyUpCommands( key, kb );', 'CL_AddKeyUpCommands( key, kb, time );'),
        ('qboolean\tanykeydown;', 'int\t\t\tanykeydown;'),
    ],
    # A motion offset is an unsigned int added to a pointer: on id's 32-bit machines a negative one wrapped, on arm64
    # it is 4 GB away.
    'client/cl_cin.c': [
        ('move8_32( status[index] + cin.mcomp[(*data)], status[index], spl );',
         'move8_32( status[index] + (int)cin.mcomp[(*data)], status[index], spl );'),
        ('move4_32( status[index] + cin.mcomp[(*data)], status[index], spl );',
         'move4_32( status[index] + (int)cin.mcomp[(*data)], status[index], spl );'),
    ],
    'qcommon/files.c': [
        # The size of a pointer, which was 4 bytes.
        ('qsort( sorted, numfiles, 4, paksort );', 'qsort( sorted, numfiles, sizeof( sorted[0] ), paksort );'),
        # Without id's product file the game runs as the demo, which the port doesn't have.
        ('static void FS_SetRestrictions( void ) {\n\tsearchpath_t\t*path;',
         'static void FS_SetRestrictions( void ) {\n\tsearchpath_t\t*path;\n\treturn;'),
    ],
    # Two of id's loops read past the 96 playing channels (S_StartSound). Where they land is up to the compiler; the
    # copy keeps the loop channels right after the playing ones, in the order the file declares them, which is what
    # the port reads there.
    'client/snd_dma.c': [('channel_t   s_channels[MAX_CHANNELS];\nchannel_t   loop_channels[MAX_CHANNELS];',
                          'struct { channel_t playing[MAX_CHANNELS]; channel_t looping[MAX_CHANNELS]; } sq3Channels;\n'
                          '#define s_channels sq3Channels.playing\n#define loop_channels sq3Channels.looping'),
                         # Two functions name a parameter s_channels.
                         ('void S_ByteSwapRawSamples( int samples', '#undef s_channels\nvoid S_ByteSwapRawSamples( int samples'),
                         ('void S_UpdateEntityPosition( int entityNum, const vec3_t origin ) {',
                          '#define s_channels sq3Channels.playing\n'
                          'void S_UpdateEntityPosition( int entityNum, const vec3_t origin ) {')],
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
    # VM_Call passes the address of its first argument as the whole list, which only works where arguments are on the
    # stack. The copy gathers them, as id's own branch for native modules does.
    'qcommon/vm.c': [('\t\tr = VM_CallInterpreted( vm, &callnum );',
                      '\t\targs[0] = callnum;\n\t\tva_start(ap, callnum);\n\t\tfor (i = 1; i < 10; i++) {\n'
                      '\t\t\targs[i] = va_arg(ap, int);\n\t\t}\n\t\tva_end(ap);\n'
                      '\t\tr = VM_CallInterpreted( vm, args );')],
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
    # A snapshot that ends on a whole byte is sent with one byte more that nothing wrote: whatever the stack held
    # there. The copy starts from zeros, as the port does.
    'server/sv_snapshot.c': [('\tbyte\t\tmsg_buf[MAX_MSGLEN];\n\tmsg_t\t\tmsg;',
                              '\tbyte\t\tmsg_buf[MAX_MSGLEN] = { 0 };\n\tmsg_t\t\tmsg;')],
    'qcommon/huffman.c': [
        (f'byte\t\tseq[65536];\n\tbyte*\t\tbuffer;\n\thuff_t\t\thuff;\n\n\tsize = mbuf->cursize - offset;\n'
         f'\tbuffer = mbuf->data{join} offset;',
         f'byte\t\tseq[65536] = {{ 0 }};\n\tbyte*\t\tbuffer;\n\thuff_t\t\thuff;\n\n\tsize = mbuf->cursize - offset;\n'
         f'\tbuffer = mbuf->data{join} offset;') for join in (' +', '+ +')],
    # A count kept in a qboolean: signed, so clamped at zero, in the Windows build; unsigned for clang.
    'client/keys.h': [('extern\tqboolean\tanykeydown;', 'extern\tint\t\t\tanykeydown;')],
    # As on x86: a float that doesn't fit an int, or isn't a number (a key's share of a frame of no time is
    # 0 / 0), becomes the lowest int, which ClampChar makes -128; arm64 would give 0 or the nearest number.
    # The bytes past a packet's last bit start from zeros, as the port's do (as sv_snapshot.c's below).
    'client/cl_input.c': [
        ('#include "client.h"\n', '#include "client.h"\nint Sq3_Truncate( float value );\n'),
        ('\tside += movespeed * CL_KeyState (&in_right);', '\tside = Sq3_Truncate( side + movespeed * CL_KeyState (&in_right) );'),
        ('\tside -= movespeed * CL_KeyState (&in_left);', '\tside = Sq3_Truncate( side - movespeed * CL_KeyState (&in_left) );'),
        ('\tside += movespeed * CL_KeyState (&in_moveright);', '\tside = Sq3_Truncate( side + movespeed * CL_KeyState (&in_moveright) );'),
        ('\tside -= movespeed * CL_KeyState (&in_moveleft);', '\tside = Sq3_Truncate( side - movespeed * CL_KeyState (&in_moveleft) );'),
        ('\tup += movespeed * CL_KeyState (&in_up);', '\tup = Sq3_Truncate( up + movespeed * CL_KeyState (&in_up) );'),
        ('\tup -= movespeed * CL_KeyState (&in_down);', '\tup = Sq3_Truncate( up - movespeed * CL_KeyState (&in_down) );'),
        ('\tforward += movespeed * CL_KeyState (&in_forward);', '\tforward = Sq3_Truncate( forward + movespeed * CL_KeyState (&in_forward) );'),
        ('\tforward -= movespeed * CL_KeyState (&in_back);', '\tforward = Sq3_Truncate( forward - movespeed * CL_KeyState (&in_back) );'),
        ('ClampChar( cmd->rightmove + m_side->value * mx )',
         'ClampChar( Sq3_Truncate( cmd->rightmove + m_side->value * mx ) )'),
        ('ClampChar( cmd->forwardmove - m_forward->value * my )',
         'ClampChar( Sq3_Truncate( cmd->forwardmove - m_forward->value * my ) )'),
        ('\tbyte\t\tdata[MAX_MSGLEN];\n\tint\t\t\ti, j;', '\tbyte\t\tdata[MAX_MSGLEN] = { 0 };\n\tint\t\t\ti, j;'),
    ],
    # The bot library's script reader and precompiler (chunk 14.1). `long` was 32 bits in id's Windows build, and a
    # double became an unsigned long through _ftol, which kept the low 32 bits of a 64-bit truncation; `long double`
    # was a double. The copies say so (DIFFERENCES.md, "The bot library's scripts").
    'botlib/l_script.h': [('\tunsigned long int intvalue;', '\tunsigned int intvalue;'),
                          ('\tlong double floatvalue;', '\tdouble floatvalue;'),
                          ('signed long int ReadSignedInt(script_t *script);', 'signed int ReadSignedInt(script_t *script);'),
                          ('long double ReadSignedFloat(script_t *script);', 'double ReadSignedFloat(script_t *script);')],
    'botlib/l_script.c': [('#include "l_libvar.h"\n', '#include "l_libvar.h"\n' + BOT_WINDOWS_LONG),
                          ('*intvalue = (unsigned long) *floatvalue;', '*intvalue = Sq3_WindowsUnsignedLong(*floatvalue);')],
    'botlib/l_struct.c': [('\tlong int intval, intmin = 0, intmax = 0;', '\tint intval, intmin = 0, intmax = 0;')],
    # Routing (chunk 14.4, DIFFERENCES.md, "Bot routing"). Without an origin, a route through portals returns the
    # caller's reachability variable unset: the copies start it at 0. AAS_NearestHideArea indexes the area flood's
    # records, made for the largest cluster, by area number, and keeps its travel times at the first map's size: the
    # copy makes enough of both. A portal area's reachability index reads past the portals: the copy reads its front
    # cluster's number, as id meant.
    'botlib/be_aas_route.c': [
        ('int traveltime, reachnum;\n\n\tif (AAS_AreaRouteToGoalArea(areanum, origin, goalareanum, travelflags, '
         '&traveltime, &reachnum))\n\t{\n\t\treturn traveltime;',
         'int traveltime, reachnum = 0;\n\n\tif (AAS_AreaRouteToGoalArea(areanum, origin, goalareanum, travelflags, '
         '&traveltime, &reachnum))\n\t{\n\t\treturn traveltime;'),
        ('int traveltime, reachnum;\n\n\tif (AAS_AreaRouteToGoalArea(areanum, origin, goalareanum, travelflags, '
         '&traveltime, &reachnum))\n\t{\n\t\treturn reachnum;',
         'int traveltime, reachnum = 0;\n\n\tif (AAS_AreaRouteToGoalArea(areanum, origin, goalareanum, travelflags, '
         '&traveltime, &reachnum))\n\t{\n\t\treturn reachnum;'),
        ('\t\t\t\t\t\t\t\t\tmaxreachabilityareas * sizeof(aas_routingupdate_t));',
         '\t\t\t\t\t\t\t\t\t(maxreachabilityareas > aasworld.numareas ? maxreachabilityareas : aasworld.numareas)'
         ' * sizeof(aas_routingupdate_t));'),
        ('\tif (!hidetraveltimes)\n', '\tif (hidetraveltimes) FreeMemory(hidetraveltimes);\n\tif (1)\n'),
    ],
    'botlib/be_aas_sample.c': [
        ('\t\tcluster = aasworld.portals[-cluster].frontcluster;\n\t\tareanum = aasworld.portals[-cluster].clusterareanum[0];',
         '\t\tareanum = aasworld.portals[-cluster].clusterareanum[0];\n\t\tcluster = aasworld.portals[-cluster].frontcluster;'),
    ],
    'botlib/l_precomp.c': [
        # __DATE__ and __TIME__ read the capture's clock in universal time (Sq3_BotClock, set by bots_script.c's
        # `botclock`), and id's free of ctime's static text, which crashes here, goes.
        ('#include "l_log.h"\n#endif //BOTLIB', '#include "l_log.h"\n'
         + 'time_t Sq3_BotClock;\nstatic char *Sq3_BotClockText(void) { return asctime(gmtime(&Sq3_BotClock)); }\n'
         + BOT_WINDOWS_LONG + '#define time(x) 0\n#define ctime(x) Sq3_BotClockText()\n'
         + '#define free(x) ((void)0)\n#endif //BOTLIB'),
        ('token.intvalue = (unsigned long) value;', 'token.intvalue = Sq3_WindowsUnsignedLong(value);'),
        # Tokens id made on the stack with some values unset: a string made by #, the number of #eval and
        # #evalfloat, and the minus sign before a negative one. The copies start them from zeros, as the port does.
        ('\tint parmnum, i;\n', '\tint parmnum, i;\n\tmemset(&token, 0, sizeof(token));\n'),
        ('void UnreadSignToken(source_t *source)\n{\n\ttoken_t token;\n',
         'void UnreadSignToken(source_t *source)\n{\n\ttoken_t token;\n\tmemset(&token, 0, sizeof(token));\n'),
        ('int PC_Directive_eval(source_t *source)\n{\n\tsigned long int value;\n\ttoken_t token;\n',
         'int PC_Directive_eval(source_t *source)\n{\n\tsigned long int value;\n\ttoken_t token;\n'
         '\tmemset(&token, 0, sizeof(token));\n'),
        ('int PC_Directive_evalfloat(source_t *source)\n{\n\tdouble value;\n\ttoken_t token;\n',
         'int PC_Directive_evalfloat(source_t *source)\n{\n\tdouble value;\n\ttoken_t token;\n'
         '\tmemset(&token, 0, sizeof(token));\n'),
    ],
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

# The server's random numbers (the checksum feed, challenges) come from the capture program, which draws them from
# id's own Q_rand so that a test can draw the same (server_clients.c).
SERVER_RANDOM = ['-Drand=Sq3_Random']

# The bot library is built as id built it (BOTLIB), and its rand is the Windows C library's, seeded by a verb (bots.c).
# Uninitialised locals read zero (be_ai_move.c reads some before setting them; DIFFERENCES.md).
BOT_FLAGS = ['-DBOTLIB', '-Drand=Sq3_BotRandom', '-ftrivial-auto-var-init=zero']

# Each command a bot sends goes through the capture program, which writes it down and runs it (server_bots.c); the
# library's hunk is the capture program's, as the collision code's is.
BOT_SERVER_FLAGS = ['-DSV_ExecuteClientCommand=Sq3_BotExecute', '-DHunk_Alloc=Sq3_HunkAlloc']

# tr_main.c defines `tr` and `ri` as assets.c does, both without a value; common symbols let them be one.
ASSET_FLAGS = ['-fcommon']

# The modules ask how much of the hunk is left; the client capture answers as the port does (client.c).
MEMORY_FLAGS = ['-DHunk_MemoryRemaining=Sq3_MemoryRemaining']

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
            + VIRTUAL_MACHINE_FILES + NETWORK_FILES + WORLD_FILES + SERVER_FILES + CLIENT_FILES + BOTLIB_FILES \
            + BOT_SERVER_FILES \
            + [name for name in EDITS if name.endswith('.h')]:
        text = (source / name).read_bytes()
        for old, new in EDITS.get(name, []):
            if text.count(old.encode()) != 1:
                sys.exit(f'{name}: expected exactly one "{old}"')
            text = text.replace(old.encode(), new.encode())
        (staged / name).write_bytes(text)
    (staged / 'qvm').mkdir()
    (staged / 'qvm/sq3_qvm.h').write_text(qvmfloat.HEADER)
    for name in qvmfloat.GAME_FILES:
        text = (source / name).read_text(encoding='latin-1')
        (staged / 'qvm' / Path(name).name).write_text(qvmfloat.floats(text, name), encoding='latin-1')
    library = (source / qvmfloat.LIBRARY_FILE).read_text(encoding='latin-1')
    (staged / 'qvm' / Path(qvmfloat.LIBRARY_FILE).name).write_text(qvmfloat.library(library), encoding='latin-1')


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


def link(program, sources, destination, staged, *flags, special=None):
    """Compiles and links one capture program, with stubs for what its files call but don't have.

    `special` maps a file to flags of its own, which come after the others.
    """
    objects = []
    for file in sources:
        output = destination / f'{program.name}-{file.stem}-{file.parent.name}.o'
        extra = (SORTED_LISTINGS if file.name == 'unix_shared.c' else
                 COLLISION_FLAGS if file.name.startswith('cm_') else
                 VIRTUAL_MACHINE_FLAGS if file.name.startswith('vm') else
                 CLIENT_FLAGS if file.name == 'cl_main.c' and not program.name.endswith('-client') else
                 MEMORY_FLAGS if file.name in ('cl_cgame.c', 'cl_ui.c') else
                 BOT_FLAGS if file.parent.name == 'botlib' else
                 VIRTUAL_MACHINE_FLAGS + SERVER_RANDOM if file.name == 'sv_init.c' else
                 SERVER_RANDOM if file.name == 'sv_client.c' and program.name.endswith(('-server', '-server-bots')) else [])
        file_flags = (special or {}).get(file, [])
        subprocess.run([*COMPILE, *flags, *extra, '-I', staged, '-I', HERE / 'id', *file_flags, '-c', file, '-o', output],
                       check=True)
        objects.append(output)
    stubs = destination / f'{program.name}-stubs.c'
    write_stubs(objects, stubs)
    subprocess.run([*COMPILE, *objects, stubs, '-o', program], check=True)


def build(destination=HERE / 'build/id'):
    """Builds the capture programs and returns the path of the first; the others add `-files`, `-assets`, `-collision`,
    `-virtual`, `-network`, `-world`, `-server`, `-server-bots`, `-movement`, `-client` or `-bots`."""
    staged = destination / 'source'
    stage_source(id_source(), staged)
    engine = [staged / name for name in ID_FILES]
    files = engine + [staged / name for name in FILE_SYSTEM_FILES]
    decoders = sorted((HERE / 'id').glob('assets*.c'))
    own = ('collision.c', 'virtualmachine.c', 'network.c', 'network_connection.c', 'world.c', 'server.c',
           'server_clients.c', 'movement.c', 'library.c', 'client.c', 'client_renderer.c', 'client_sound.c',
           'client_director.c', 'server_bots.c')
    bots = sorted((HERE / 'id').glob('bots*.c'))
    verbs = [file for file in sorted((HERE / 'id').glob('*.c'))
             if file not in decoders + bots and file.name not in own]
    program = destination / 'idcapture'
    link(program, engine + [file for file in verbs if file.name != 'files.c'], destination, staged)
    link(destination / 'idcapture-files', files + verbs, destination, staged, '-DSQ3_FILE_SYSTEM')
    link(destination / 'idcapture-assets', files + verbs + decoders + [staged / name for name in JPEG_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_ASSETS', *ASSET_FLAGS)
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
    link(destination / 'idcapture-world',
         files + verbs + [HERE / 'id/world.c'] + [staged / name for name in COLLISION_FILES + WORLD_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_COLLISION', '-DSQ3_WORLD')
    server = [name for name in NETWORK_FILES if not name.startswith('client/')]
    link(destination / 'idcapture-server',
         files + verbs + [HERE / 'id/server.c', HERE / 'id/server_clients.c']
         + [staged / name for name in COLLISION_FILES + VIRTUAL_MACHINE_FILES + server + WORLD_FILES + SERVER_FILES
            + ['client/cl_net_chan.c']],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_SERVER')
    link(destination / 'idcapture-server-bots',
         files + verbs + [HERE / 'id/server.c', HERE / 'id/server_clients.c', HERE / 'id/server_bots.c']
         + [staged / name for name in COLLISION_FILES + VIRTUAL_MACHINE_FILES + server + WORLD_FILES + SERVER_FILES
            + ['client/cl_net_chan.c'] + BOT_SERVER_FILES + BOTLIB_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_SERVER', '-DSQ3_SERVER_BOTS',
         special={staged / name: BOT_SERVER_FLAGS for name in BOT_SERVER_FILES})
    link_movement(destination, staged, files + verbs)
    link(destination / 'idcapture-bots',
         files + verbs + [HERE / 'id/collision.c'] + bots + [staged / name for name in COLLISION_FILES + BOTLIB_FILES],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_COLLISION', '-DSQ3_BOTS', '-I', staged / 'botlib')
    messages = ['qcommon/msg.c', 'qcommon/huffman.c', 'qcommon/net_chan.c']
    link(destination / 'idcapture-client',
         files + verbs + [HERE / 'id/client.c', HERE / 'id/client_renderer.c', HERE / 'id/client_sound.c',
                            HERE / 'id/client_director.c']
         + [staged / name for name in COLLISION_FILES + VIRTUAL_MACHINE_FILES + messages + CLIENT_FILES
            + ['client/snd_mem.c']],
         destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_CLIENT',
         # S_LoadSound stamps a sound with the engine's clock, which is the client's here (client_director.c).
         special={staged / 'client/snd_mem.c': ['-DCom_Milliseconds=DirectorMilliseconds']})
    return program


def link_movement(destination, staged, others):
    """Builds `idcapture-movement`: the game's shared files and library as qvmfloat.py stages them, names prefixed."""
    game = [staged / 'qvm' / Path(name).name for name in qvmfloat.GAME_FILES + [qvmfloat.LIBRARY_FILE]]
    floats = ['-include', staged / 'qvm/sq3_qvm.h', '-I', staged / 'game']
    names = set()
    for file in game:
        output = destination / f'names-{file.stem}.o'
        subprocess.run([*COMPILE, '-I', staged, *floats, '-c', file, '-o', output], check=True)
        names |= {name[1:] for name in symbols([output], '-g', '-U')}
    renames = qvmfloat.renames(names)
    special = {file: floats + renames for file in game}
    special[HERE / 'id/movement.c'] = renames
    special[HERE / 'id/library.c'] = renames
    link(destination / 'idcapture-movement',
         others + [HERE / 'id/collision.c', HERE / 'id/movement.c', HERE / 'id/library.c']
         + [staged / name for name in COLLISION_FILES]
         + game, destination, staged, '-DSQ3_FILE_SYSTEM', '-DSQ3_COLLISION', '-DSQ3_MOVEMENT', special=special)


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
    for name, script in (('collision', collision.script), ('virtual-machine', virtualmachine.script),
                         ('network', network.script), ('world', world.script),
                         ('server-game-state', server.game_state_script), ('movement', movement.script),
                         ('movement-library', library.script),
                         ('assets-world', render.script), ('assets-roq', roq.script),
                         ('bots-aas', aas.script), ('bots-movement', aasmove.script),
                         ('bots-routing', aasroute.script), ('bots-chat', bots_chat.script)):
        made.append(work / f'{name}.script')
        made[-1].write_text(script())
    runs = [('math.txt', ['math'])]
    runs += [(f'{script.stem}.txt', ['script', script]) for script in sorted((HERE / 'id/scripts').glob('*.script')) + made]
    for name, arguments in runs:
        output, folder, used = work / name, work, program
        if name.startswith(('files-', 'assets-', 'collision', 'virtual-', 'network', 'world', 'server-', 'movement',
                            'bots-')):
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
    # The movement trace is too long to pin, so its summary is; the whole of it is left for finding a difference.
    whole = captured.pop('movement.txt')
    (HERE / 'captures').mkdir(exist_ok=True)
    (HERE / 'captures/movement.txt').write_bytes(whole)
    captured['movement.tsv'] = movement.summary(whole)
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


# The settings of each pass over the retail images: id's defaults, then full size with id's smoother mipmaps.
RETAIL_TEXTURE_PASSES = {'texture': [], 'texture-smooth': [('r_picmip', '0'), ('r_simpleMipMaps', '0')]}
# Textures made between restarts of the image list, well under id's limit of 2,048.
RETAIL_TEXTURES_PER_LIST = 1000


def retail_texture_steps(names):
    """The steps that make every retail image a mipmapped, picmipped, repeating texture under each pass's settings."""
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount']
    for settings in RETAIL_TEXTURE_PASSES.values():
        steps += [f'force\t{name}\t{value}' for name, value in settings] + ['glconfig\t1\t32\t16384\t1']
        for start in range(0, len(names), RETAIL_TEXTURES_PER_LIST):
            steps += ['initimages'] + [f'find\t{name}\t1\t1\trepeat' for name in names[start:start + RETAIL_TEXTURES_PER_LIST]]
    return steps


def capture_retail_textures(program, archives, work):
    """Runs every image of the owner's archives through id's texture upload (tr_image.c).

    Returns the whole trace, and the summary that is pinned: for each pass the number of images, and the size and
    CRC-32 of what id gave OpenGL for them, without messages and with errors reduced to the word.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename.lower() for entry in contents.infolist()
                      if entry.file_size and entry.filename.lower().endswith(('.tga', '.jpg'))}
    script, output = work / 'retail.script', work / 'retail-textures.txt'
    script.write_text('\n'.join(retail_texture_steps(sorted(names))) + '\n')
    subprocess.run([program.with_name('idcapture-assets'), 'script', script, output], check=True, timeout=1200,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    passes = trace.split(b'\n> glconfig\t')[1:]
    summary = []
    for kind, text in zip(RETAIL_TEXTURE_PASSES, passes):
        blocks = []
        for block in text.split(b'\n> ')[1:]:
            step, *rows = block.splitlines()
            if step.startswith(b'find\t'):
                rows = [b'error' if row.startswith(b'error\t') else row for row in rows]
                blocks.append(step + b'\n' + without_messages(rows))
        summary.append(digest_row(kind, blocks))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_films(program, archives, work):
    """Decodes every film in the owner's archives with id's cl_cin.c (roq.py).

    Returns the whole trace, which is never pinned, and its summary (`roq.retail_summary`), which is.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename for entry in contents.infolist()
                      if entry.file_size and entry.filename.lower().endswith('.roq')}
    script, output = work / 'retail.script', work / 'retail-roq.txt'
    script.write_text('\n'.join(roq.retail_steps(sorted(names, key=str.lower))) + '\n')
    subprocess.run([program.with_name('idcapture-assets'), 'script', script, output], check=True, timeout=1200,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    return trace, roq.retail_summary(trace)


# The cvars of each pass over the retail materials: id's defaults, vertex lighting, then the fast paths with detail
# stages dropped.
RETAIL_MATERIAL_PASSES = {
    'material': [],
    'material-vertex': [('r_vertexLight', '1')],
    'material-fast': [('r_ignoreFastPath', '0'), ('r_detailtextures', '0')],
}
# Each name is found for the first lightmap, no light, vertex light, the white image and the screen.
RETAIL_MATERIAL_LIGHTMAPS = ['0', '-1', '-3', '-2', '-4']
# Names found between restarts of the shader list, so that neither id's shaders nor its images run out.
RETAIL_MATERIALS_PER_LIST = 400


def retail_material_steps(names):
    """The steps that find every name for every kind of light under each pass's cvars."""
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount']
    for settings in RETAIL_MATERIAL_PASSES.values():
        steps += [f'force\t{name}\t{value}' for name, value in settings]
        for start in range(0, len(names), RETAIL_MATERIALS_PER_LIST):
            steps.append('initshaders\t1')
            steps += [f'findshader\t{name}\t{lightmap}\t1' for name in names[start:start + RETAIL_MATERIALS_PER_LIST]
                      for lightmap in RETAIL_MATERIAL_LIGHTMAPS]
        steps += [f'force\t{name}\t{value}' for name, value in DEFAULT_MATERIAL_CVARS if name in dict(settings)]
    return steps


# The defaults that a pass's cvars go back to afterwards (tr_init.c).
DEFAULT_MATERIAL_CVARS = [('r_vertexLight', '0'), ('r_ignoreFastPath', '1'), ('r_detailtextures', '1')]


def capture_retail_materials(program, archives, work):
    """Finishes every retail shader, and an implicit shader for every retail image, with id's tr_shader.c.

    Returns the whole trace, and the summary that is pinned: the digest of the names, then for each pass the number
    of finds and the size and CRC-32 of the shaders id made for them.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    images = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            images |= {entry.filename.lower() for entry in contents.infolist()
                       if entry.file_size and entry.filename.lower().endswith(('.tga', '.jpg'))}
    script, listing = work / 'names.script', work / 'names.txt'
    script.write_text('force\tfs_basepath\tdata\nforce\tfs_homepath\thome\nmount\nscripts\nmaterials\n')
    subprocess.run([program.with_name('idcapture-assets'), 'script', script, listing], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    scripted = {row[5:].decode('latin-1').lower() for row in listing.read_bytes().splitlines()
                if row.startswith(b'name\t')}
    names = sorted(scripted | {image.split('.')[0] for image in images})
    script, output = work / 'retail.script', work / 'retail-materials.txt'
    script.write_text('\n'.join(retail_material_steps(names)) + '\n', encoding='latin-1')
    subprocess.run([program.with_name('idcapture-assets'), 'script', script, output], check=True, timeout=1800,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    summary = [digest_row('names', [name.encode('latin-1') + b'\n' for name in names])]
    lists = -(-len(names) // RETAIL_MATERIALS_PER_LIST)
    blocks = {kind: [] for kind in RETAIL_MATERIAL_PASSES}
    restarts = 0
    for block in trace.removeprefix(b'> ').split(b'\n> '):
        if block.startswith(b'initshaders\t'):
            restarts += 1
        elif block.startswith(b'findshader\t'):
            blocks[list(RETAIL_MATERIAL_PASSES)[(restarts - 1) // lists]].append(block.rstrip(b'\n') + b'\n')
    summary += [digest_row(kind, found) for kind, found in blocks.items()]
    return trace, b'\n'.join(summary) + b'\n'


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


def capture_retail_world(program, archives, work):
    """Loads three retail maps with id's renderer, draws 50 views of each and samples its light grid (render.py).

    Returns the whole trace, and a summary of it: a row with each step and the digest of what it wrote, without
    what id printed.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-world.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *render.retail_steps(archives)]) + '\n')
    subprocess.run([program.with_name('idcapture-assets'), 'script', script, output], check=True, timeout=1800,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace.split(b'\n> initshaders', 1)[-1], re.MULTILINE):
        sys.exit(f"id's renderer stopped on a retail map: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        summary.append(digest_row(step.decode('latin-1'), [without_messages(rows)]))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_aas(program, archives, work, steps=None):
    """Loads the area awareness files of three retail maps with id's bot library and asks each 5,000 of every
    query (aas.py), or runs `steps` instead (aasmove.py's movement predictions).

    Returns the whole trace, and a summary of it: a row with each step and the digest of what it wrote, without
    what id printed. A step that loads a map keeps its `map` row.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-aas.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *(steps or aas.retail_steps())]) + '\n')
    subprocess.run([program.with_name('idcapture-bots'), 'script', script, output], check=True, timeout=900,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's bot library stopped on a retail map: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        if step.startswith(b'loadmap'):
            summary.append(b'\t'.join([step, *(row for row in rows if row.startswith(b'map\t'))]))
        else:
            summary.append(digest_row(step.decode('latin-1'), [without_messages(rows)]))
    return trace, b'\n'.join(summary) + b'\n'


def retail_bot_script_steps(names):
    """The steps that read every bot script of the retail archives with id's precompiler, as the bot library does.

    The library reads its files from `botfiles` (`PC_SetBaseFolder` in be_ai_chat.c and the others), so an
    `#include` finds its file there. A step reads until the end or the first error.
    """
    return ['pcbase\tbotfiles'] + [f'pcsource\t{name.removeprefix("botfiles/")}\t1000000' for name in names]


def capture_retail_bot_scripts(program, archives, work):
    """Reads every bot script of the owner's archives (`botfiles/**.c` and `.h`) with id's precompiler (T14.1).

    Returns the whole trace, and a summary of it: a row with each step and the digest of everything it wrote,
    what id printed included, because a warning is part of reading a file.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename for entry in contents.infolist()
                      if entry.filename.lower().startswith('botfiles/') and entry.filename.lower().endswith(('.c', '.h'))}
    script, output = work / 'retail.script', work / 'retail-bot-scripts.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *retail_bot_script_steps(sorted(names, key=str.lower))]) + '\n')
    subprocess.run([program.with_name('idcapture-bots'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's bot library stopped on a retail script: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        summary.append(digest_row(step.decode('latin-1'), [row + b'\n' for row in rows]))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_bot_ai(program, archives, work):
    """Loads every character and weight file of the owner's archives with id's bot library (T14.5, bots_ai.py).

    Returns the whole trace, and a summary of it: a row with each step and the digest of everything it wrote,
    what id printed included.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename for entry in contents.infolist()}
    script, output = work / 'retail.script', work / 'retail-bot-ai.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *bots_ai.retail_steps(names)]) + '\n')
    subprocess.run([program.with_name('idcapture-bots'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's bot library stopped on a retail character or weight file: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        summary.append(digest_row(step.decode('latin-1'), [row + b'\n' for row in rows]))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_bot_chat(program, archives, work):
    """Reads the retail chat files and builds lines from every retail chat with id's bot library (T14.5, bots_chat.py).

    Returns the whole trace, and a summary of it: a row with each step and the digest of everything it wrote,
    what id printed included.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    chat_files = {}
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            for entry in contents.infolist():
                lower = entry.filename.lower()
                if lower.startswith('botfiles/bots/') and lower.endswith('_t.c'):
                    chat_files[entry.filename] = contents.read(entry)
    script, output = work / 'retail.script', work / 'retail-bot-chat.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *bots_chat.retail_steps(chat_files)]) + '\n')
    subprocess.run([program.with_name('idcapture-bots'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's bot library stopped on a retail chat file: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        summary.append(digest_row(step.decode('latin-1'), [row + b'\n' for row in rows]))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_bot_goals(program, archives, work):
    """Runs id's bot library's goals, movement and weapons on three retail maps (T14.5, bots_goals.py).

    Returns the whole trace, and a summary of it: a row with each step and the digest of everything it wrote,
    what id printed included.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-bot-goals.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *bots_goals.retail_steps()]) + '\n')
    subprocess.run([program.with_name('idcapture-bots'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's bot library stopped on a retail map: {failed[0].decode()}")
    summary = []
    for block in trace.removeprefix(b'> ').split(b'\n> ')[3:]:
        step, *rows = block.splitlines()
        summary.append(digest_row(step.decode('latin-1'), [row + b'\n' for row in rows]))
    return trace, b'\n'.join(summary) + b'\n'


def capture_retail_movement(program, archives, work):
    """Runs the game's movement rules on the owner's maps; returns the whole trace and its summary (movement.py)."""
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    names = set()
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
        with zipfile.ZipFile(archive) as contents:
            names |= {entry.filename.lower() for entry in contents.infolist() if entry.filename.lower().endswith('.bsp')}
    script, output = work / 'retail.script', work / 'retail-movement.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *movement.retail_steps(sorted(names))]) + '\n')
    subprocess.run([program.with_name('idcapture-movement'), 'script', script, output], check=True, timeout=900,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    trace = output.read_bytes()
    if failed := re.findall(rb'^(?:fatal|error|nospawn)\b.*', trace, re.MULTILINE):
        sys.exit(f"id's movement code stopped on a retail map: {failed[0].decode()}")
    return trace, movement.summary(trace)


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


def capture_retail_server(program, archives, work, steps=None):
    """Spawns retail maps in id's server with the retail game module, then runs any other steps (server.py).

    Returns the whole trace, which holds the game's text and is never pinned, and its summary (server.py), which is.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-server.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *(steps or server.steps())]) + '\n')
    subprocess.run([program.with_name('idcapture-server'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    blocks = output.read_bytes().removeprefix(b'> ').split(b'\n> ')[3:]
    # With `developer` on, id prints the folder it runs in (`fs_basepath`'s default, `Sys_Cwd`), which is a new
    # temporary folder each time: it is written as `<work>`, so that the summary is the same in every run.
    trace = (b'> ' + b'\n> '.join(blocks)).replace(str(folder.resolve()).encode(), b'<work>')
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's server stopped: {failed[0].decode()}")
    return trace, server.summary(trace)


def capture_retail_bot_match(program, archives, work):
    """Plays the match of three bots on `q3dm1` in id's server with its bot library (bots_match.py, server_bots.c).

    Returns the whole trace, which holds the game's text and is never pinned, and its summary (bots_match.py), which
    is.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    script, output = work / 'retail.script', work / 'retail-bot-match.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount',
                                 *bots_match.steps()]) + '\n')
    subprocess.run([program.with_name('idcapture-server-bots'), 'script', script, output], check=True, timeout=600,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    blocks = output.read_bytes().removeprefix(b'> ').split(b'\n> ')[3:]
    # As for the server captures: the folder id runs in is a new temporary one each time.
    trace = (b'> ' + b'\n> '.join(blocks)).replace(str(folder.resolve()).encode(), b'<work>')
    if failed := re.findall(rb'^(?:fatal|error)\t.*', trace, re.MULTILINE):
        sys.exit(f"id's server stopped: {failed[0].decode()}")
    return trace, bots_match.summary(trace)


def capture_retail_client(program, archives, work, steps, damaged=False, calls=True):
    """Runs id's client with the retail cgame and user interface (client.py), and returns the whole trace, which holds
    the game's text and is never pinned, and its summary (client.py), which is.

    With `damaged`, the damaged copies of the retail recording are put in the home folder first, as loose files.
    Without `calls`, the summary leaves the renderer's and sound system's calls out.
    """
    folder = work / 'retail'
    (folder / 'data/baseq3').mkdir(parents=True)
    for archive in archives:
        (folder / 'data/baseq3' / archive.name).symlink_to(archive.resolve())
    if damaged:
        demos = folder / 'home/baseq3/demos'
        demos.mkdir(parents=True)
        with zipfile.ZipFile(next(archive for archive in archives if archive.name == 'pak8.pk3')) as contents:
            original = contents.read(client.DEMO)
        for name, data in client.damaged(original).items():
            (demos / name).write_bytes(data)
    script, output = work / 'retail.script', work / 'retail-client.txt'
    script.write_text('\n'.join(['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount', *steps]) + '\n')
    subprocess.run([program.with_name('idcapture-client'), 'script', script, output], check=True, timeout=900,
                   capture_output=True, cwd=folder, env={**os.environ, 'HOME': str(work)})
    blocks = output.read_bytes().removeprefix(b'> ').split(b'\n> ')[3:]
    trace = b'> ' + b'\n> '.join(blocks)
    if failed := client.errors(trace):
        sys.exit(f"id's client stopped: {failed[0].decode()}")
    return trace, client.summary(trace, calls)


if __name__ == '__main__':
    print(build())
