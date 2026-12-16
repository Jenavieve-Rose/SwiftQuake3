<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Comparison harness

The runnable references for SwiftQuake3's parity tests. There are two, both used for **comparison
only**: nothing built here is linked into or shipped with the port.

- **id's own C files** (`idcapture.py`), for code that runs without the rest of the engine. A few
  files of `Quake-III-Arena/code` compile for arm64 with the edits listed in `EDITS`. This is the oracle
  from Phase 1 on (owner's decision, 14 December 2026), because ioquake3 changed much of that code.
- **ioquake3** (`build.py`), built from the workspace's `ioq3-main` for arm64 with small capture hooks,
  for what needs a whole engine. Where it and id's 1.32b source disagree, the id source wins
  ([DIFFERENCES.md](DIFFERENCES.md)).

Run both with `Scripts/parity.sh`. `python3 Reference/reproduce.py --id-only` runs what needs no retail data, cmake or
SDL2: every capture from id's files except the four whose names start with `retail-`.

| File | Purpose |
| --- | --- |
| `build.py` | Checks `ioq3-main` against the pinned digest, copies it, adds `capture/`, applies `patches/` and builds with CMake into `Reference/build` (ignored by git): `ioq3ded` and `ioquake3`, arm64 only, `-ffp-contract=off`, `renderergl1` linked in, no game libraries. Fails if either binary contains a fused multiply-add instruction |
| `ioq3-source.sha256` | Digest of the exact `ioq3-main` files the fixtures were captured from. Re-pin with `build.py --pin-source` only together with re-capturing every fixture |
| `patches/01-arm64-scalar-build.patch` | Build settings ioquake3 hard-codes: arm64 only, no link-time optimisation |
| `patches/02-capture-hooks.patch` | The six call sites of the hooks: seed, system randomness, clock, command registration, source list, and no window or sound in a capture run |
| `patches/03-openal-capture.patch` | The `sq3_openal` hooks: a row for each sound call in `snd_main.c`, and after each update the listener and every source read back from OpenAL (`snd_openal.c`) |
| `capture/sq3_capture.c`, `.h` | The injected seed (`SQ3_SEED`), the injected clock (`SQ3_CLOCK_STEP_MSEC`: every read advances it by that many milliseconds) and the `sq3_*` capture commands |
| `capture/sq3_network.c` | The `sq3_network` command of the client build: both ends of a protocol 71 connection over the loopback, and the text of addresses |
| `capture/sq3_openal.c` | The `sq3_openal` command: opens and closes the file the OpenAL hooks write |
| `capture/sq3_screen.c` | The `sq3_realtime` command of the client build: the time the user interface was last drawn at; and `sq3_view`, which draws one view of the loaded world and takes a screenshot of it |
| `idcapture.py` | Copies id's files and headers into `Reference/build/id`, makes the `EDITS` in the copies, builds them with the capture program and runs every script. id's tree is never written to. A call to an engine function that isn't linked stops the capture |
| `id/*.c`, `capture.h` | The capture program: one file of script verbs per subject (`console.c`, `keys.c`, `text.c`, `host.c`, `files.c`), the maths capture (`math.c`), and what stands in for the rest of the engine (`main.c`). `assets*.c` run id's decoders: they include id's renderer and sound files, to reach their static functions. `collision.c` drives id's `cm_*.c`, and `virtualmachine.c` drives `vm.c` and `vm_interpreted.c`. `network.c` and `network_connection.c` drive `msg.c`, `huffman.c`, `net_chan.c` and the files of the client and server that connect them. `world.c` drives `sv_world.c` and `sv_game.c` on the collision maps, and `server.c` spawns retail maps with `sv_init.c` and the retail game module. `client.c` drives id's client (`cl_*.c`) with the retail cgame and user interface, through the recording renderer of `client_renderer.c` and the recording sound system of `client_sound.c`, which write every call as a row |
| `id/GL/` | Two headers that let id's renderer headers compile on macOS. Nothing calls OpenGL |
| `id/scripts/*.script` | The capture scripts, one step to a line: a verb and tab-separated fields. The `files-*` and `assets-*` ones run in a folder of their own with a program that links id's real `files.c` and `unzip.c`, and for the assets id's decoders and its `jpeg-6`; their `pak` and `loose` lines say which archives and files to make there |
| `collision.py` | Makes the map and the script of the collision capture: rooms, slanted solids, curves of every shape, moving parts, portals, and thousands of seeded traces. For the retail maps it makes a script for each |
| `virtualmachine.py` | Assembles the made-up programs of the virtual machine's tests: every instruction on 529 pairs of values, 10,000 random sequences, and 14 faults |
| `network.py` | Makes the script of the network capture: numbers of every width, states and commands with seeded changes, channels that lose, repeat and reorder packets, and a client that joins a server |
| `world.py` | Makes the script of the server world capture: entities of every shape placed, moved and taken away at random, with lists, traces and contents between |
| `server.py` | Makes the scripts of the server captures: four retail maps spawned one after another, some with another game type; scripted players on `q3dm1`; one player through 200 server frames; the operator's commands; and game states for made-up levels. Also the summary of a retail trace that is pinned: game text is kept as sizes and CRC-32s, and `Cvar_Set2`'s lines for developers are left out |
| `client.py` | Makes the scripts of the client captures: the retail recording `four.dm_68` played in real time and as a timedemo, damaged copies of its start (messages lost, cut short, too long, garbage), and keys, mouse and joystick on a connection with no server. Also their pinned summary: rows of numbers as they are, and each frame's renderer and sound calls as a count and a CRC-32 |
| `render.py` | Makes the map and the script of the world renderer capture: faces of every culling, patches that are stitched, a nodraw patch, triangles, a flare, a fog, lightmaps, a light grid, clusters, areas and a door, then 60 seeded views and 200 light samples; and the steps for three retail maps |
| `protocol71.py` | Makes the script that ioquake3 runs for `protocol-71.txt` |
| `audio.py` | Builds the second client with OpenAL on (`build.py`, into `build/openal`) and plays `four.dm_68` through it as a timedemo with `sq3_openal`, writing `captures/openal.txt` with its settings. Not repeatable as a whole, because OpenAL frees sources on the audio device's clock, so never pinned |
| `screen.py` | Runs ioquake3's client in a 640 × 480 window on the retail main menu and writes `captures/main-menu.tga` with `main-menu.txt` (its `realtime` and settings); then on `q3dm1` it draws seven named views with `sq3_view` from a config file and writes `captures/view-*.tga` with `views.txt`. Retail art, so never pinned |
| `deflate.py` | Compresses generated data with zlib in every way DEFLATE allows, from 1 byte to 8 MB |
| `reproduce.py` | Builds, runs the ioquake3 captures in a private folder that links only `pak0.pk3` … `pak8.pk3`, and compares every capture with its pinned fixture byte for byte. Stops if ioquake3 reports an archive that fails id's checksum |
| `inputs/` | Capture inputs |
| `Fixtures/` | Pinned traces that only `reproduce.py` reads. Every other fixture is in `Engine/Tests/<Module>Tests/Fixtures`, beside the tests that read it |
| `captures/` | The latest run's output and `reference.log` (ignored by git) |

## Traces

Tab-separated text. A backslash is written `\\` and every byte outside printable ASCII `\xNN`.

### From ioquake3

| Fixture | Command | Rows | Consumer |
| --- | --- | --- | --- |
| `reference-identity.tsv` | `sq3_identity` | Version, architecture, protocols, the first three values of the seeded generator, two clock intervals | The harness itself: proves the build settings and both injections |
| `command-tokens.tsv` | `sq3_tokens` over `inputs/command-lines.txt` | Per input line: `Cmd_Argc()`, `Cmd_Args()`, then each `Cmd_Argv()` | T1.2 |
| `protocol-71.txt` | `sq3_network` over `protocol71.py`'s script, on q3dm1 | Every packet of two connections with checksums, each with one bit changed too; a client joining, with right and wrong challenges; the server's replies; 28 addresses | T6.8 |

Not pinned: `main-menu.tga` (`screenshot` after `sq3_realtime`, by `screen.py`) is made of retail art, so it stays in `captures/`; T9.6 (`MainMenuProbeTests`) reads it from there and is skipped without it. Nor are `view-*.tga` and `views.txt`, `q3dm1` from seven named viewpoints, which T10.5 (`WorldViewProbeTests`) reads. Nor is `openal.txt` (`audio.py`), which T12.9 (`OpenALPlacementTests`) reads.

### From id's C files

A script trace repeats each step after `> `, then lists what the step did: `print` (console text), `probe`
(a test command and its arguments), `forward` (a line for the server), or the rows the verb asks for.

| Fixture | Covers | Consumer |
| --- | --- | --- |
| `math.txt` | 1,000 seeded inputs for each `q_math.c` function, as bit patterns; the 162 byte directions; the random generators | T1.5 |
| `script-tokens.txt` | `COM_ParseExt`, `COM_Compress`, `SkipBracedSection`, with line counts | T1.3 |
| `text.txt` | Comparison, colour codes, info strings, paths, `Com_Filter`, `Com_BlockChecksum` | T1.3, T1.4, T1.7 |
| `command-buffer.txt` | Splitting, `wait`, `exec`, `vstr`, `echo`, `cmdlist`, and the 16,384 / 1,024 / 1,024 limits | T1.2 |
| `cvars.txt`, `cvar-limit.txt` | Every flag rule, every variable command, info strings, and the 1,024-variable limit | T1.4 |
| `keys.txt` | The 256 key names, binding commands, `+button` press and release | T1.6 |
| `edit-field.txt` | Editing, scrolling, paste, the 32-line history, completion | T1.6 |
| `host-clock.txt` | `Com_Frame` pacing and `Com_ModifyMsec`: 231 frame steps, `com_maxfps` 85 among them | T1.1 |
| `startup.txt` | `+set` and `+command` parsing, safe mode, the text of `q3config.cfg` | T1.8 |
| `files-search.txt` | Search order, names, listings, mods, `path`, `dir`, `fdir`, `touchFile`, saved files, changes of game | T2.1 |
| `files-pure.txt` | Archive and pure checksums, archives in use, a pure server's limits and order | T2.5 |
| `files-handles.txt` | Reading, writing, appending and seeking through handles | T2.1 |
| `assets-images.txt` | Every TGA and JPEG variant with a checksum of its pixels, the `.tga` to `.jpg` rule, skins | T3.3, T3.6 |
| `assets-models.txt` | Levels of detail, surfaces, unpacked vertices, tags, sounds, a font | T3.4, T3.6 |
| `assets-materials.txt` | Every directive of a material script, right and wrong: what `ParseShader` makes of it and what it prints | T3.5 |
| `collision.txt` | A made-up map: its curves' planes and facets, visibility, area portals, leafs, contents, and traces of points, boxes and capsules against the world, moving parts, boxes and capsules, turned ones among them | T4.1, T4.2, T4.4, T4.5 |
| `virtual-machine.txt` | id's interpreter on those programs: a checksum of every instruction's results, the result of every sequence, and checksums of the memory | T5.1, T5.2, T5.8 |
| `operations.qvm`, `sequences.qvm`, `faults.qvm` | The programs themselves. They hold nothing of the game | T5.1, T5.2, T5.4, T5.8 |
| `retail-virtual-machine.txt` | The retail modules with a host that answers zero: results, and checksums of their system calls and memory | T5.7, T5.9 |
| `network.txt` | Numbers, text, compression, user commands, entities and players as id writes and reads them; the packets, scrambles and log lines of `net_chan.c` and both `*_net_chan.c`; every packet outside a connection | T6.1 to T6.6 |
| `world.txt` | The server's entities on the two made-up maps: where linking puts them, the 31 sectors, box lists up to and over their limit, traces against everything and against one entity, contents at points | T7.1, T7.2 |
| `retail-server.txt` | Four retail maps spawned with the retail game module and bots off: what the game printed, every configstring, the entities and their baselines, the variables the server set, and the time | T7.4 |
| `retail-clients.txt` | Scripted loopback players on retail `q3dm1`: connecting, the game state, entering the world, moves, reliable commands both ways, flood protection, lost commands, reconnecting, kicks, overflow, timeouts and drops; every packet's size and checksum and every client's state after each step | 7.4 (no test row of its own) |
| `retail-commands.txt` | The operator's commands on retail `q3dm1` with a loopback player: `status`, `serverinfo`, `systeminfo`, `dumpuser`, `sectorlist`, `heartbeat`, `kick`, `clientkick`, `banUser`, `banClient` and `say`, with mistakes; frames at `sv_fps` 10, 0 and 20 and of a whole second; `map_restart` at once, twice in a frame and after a warmup; a missing map, `map`, `devmap`, a restart for a new `sv_maxclients` and `spmap`, each with the player joining again; `killserver` and commands with no server | T7.6, T7.7 |
| `retail-snapshots.txt` | A scripted loopback player on retail `q3dm1` through 200 server frames (`SV_Frame`): its moves before each frame, every snapshot's size and checksum, snapshots it loses so that later ones change older frames or are sent whole, a frame in two parts, a lower rate and `snaps` for the last frames, which a client on the local network doesn't get, and every client's state after each step | T7.5 |
| `server-game-state.txt` | Game states and their fragments, byte for byte, for two made-up levels, one with 64 slots, every configstring and every baseline | T7.3 |
| `retail-game-state.txt` | The game state that `demos/four.dm_68` starts with: sizes and checksums of its strings and baselines | T6.7 |
| `assets-world.txt` | `render.py`'s map loaded lightmapped and vertex lit: its lightmaps, fogs, surfaces, patches after stitching, nodes and light grid; patches tessellated from near and far; 60 views with entities, sprites, lights, polygons and area masks, and one past the 32-light and 1,023-entity limits, each with its cluster, far plane, visible leaves and sorted draw surfaces; 200 light-grid samples | T10.1, T10.3, T10.4, T10.7 |
| `assets-roq.txt` | id's `cl_cin.c` on `roq.py`'s films (every chunk kind and code, packets, a 64 KB chunk, stereo and mono sound, films cut short and files that aren't films): each frame's checksum and each sound chunk; then films played on a clock as the modules and the console play them, two at once, looping, holding, drawn, uploaded, stopped and closed, with the `cinematic` command and `nextmap` | T13.5 |

`retail-collision.tsv` covers the 36 retail maps (T4.3, T4.6). It has a row for each step: its size and its CRC-32, with
the maps' checksums as they are. q3dm1, q3dm6 and q3dm17 have 10,000 traces of a box and 10,000 of a capsule each.
The whole trace, 128 MB, stays in `captures/retail-collision.txt`.

`retail-assets.tsv` covers every asset of the nine archives (T3.7). It has a row for each kind: how many there are,
the size of their part of the trace and its CRC-32. The trace itself has names from the game's files, so it stays
in `captures/retail-assets.txt`.

`retail-world.tsv` covers `q3dm1`, `q3dm6` and `q3dm17` drawn by id's renderer code (T10.2, T10.4, T10.7): a row for each step, with the size and CRC-32 of its rows: 50 views from the maps' entities and 1,000 light-grid samples for each map. The trace, which has names from the game's files, stays in `captures/retail-world.txt`.

`retail-roq.tsv` covers the eleven films of the nine archives decoded by id's `cl_cin.c` (T13.5): for each, in name order, the number of frames and sound chunks and the size and CRC-32 of its rows. The trace stays in `captures/retail-roq.txt`.

`deflate.tsv` has a row for each stream: name, size, period of the generated data, CRC-32 and the stream in
base 64. T2.4 reads it.

What `command-tokens.tsv` shows about `Cmd_TokenizeString` (`cmd.c`), all of which the
Swift tokenizer has to reproduce:

- `char` is signed, so outside quotes every byte of 0x80 or more counts as whitespace: `café au lait`
  is three tokens, `caf`, `au`, `lait` (line 29). Inside quotes the bytes survive (line 30).
- `//` ends the line even in the middle of a word (`a//b` gives `a`), and `/* */` splits a word
  (`x/*y*/z` gives `x`, `z`). Neither is a comment inside quotes.
- A quote starts a new token in the middle of a word (`a"b"c` gives `a`, `b`, `c`), an unterminated
  quote runs to the end of the line, and `\"` is not an escape.

## Requirements

For the ioquake3 half: `cmake`, the Xcode command-line tools, and an installed SDL2 (`brew install sdl2`). The SDL2 binary
bundled with ioquake3 is not used: it is a downloaded, unsigned library that macOS refuses to load.
The retail data is read through links and never modified.
