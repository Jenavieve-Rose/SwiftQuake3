<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Where the reference differs from Quake III Arena 1.32b

The whole-engine reference is ioquake3 (`ioq3-main`), not id's 1.32b. The id source in
`Quake-III-Arena/code` defines correct behaviour (design doc D-6, risk R11); this file lists every
difference found so far that a parity test could trip over, and what the test does about it. It also lists
where the port itself departs from id's code on purpose.

Add a row in the phase that finds a difference. A capture may only be pinned for behaviour where
the two trees agree, or where the row below says how the difference is neutralised.

## Found

| Area | id 1.32b | ioquake3 reference | Consequence for parity tests | Found |
| --- | --- | --- | --- | --- |
| Network protocol | `PROTOCOL_VERSION 68` (`qcommon.h`) | `PROTOCOL_VERSION 71`, with `PROTOCOL_LEGACY_VERSION 68`; the `protocol` cvar reads 68 (`reference-identity.tsv`) | Protocol 68 is checked against id's code, and protocol 71 (design doc D-15, owner's call of 9 Dec 2026) against ioquake3, its only reference: `protocol-71.txt` since Phase 6, and whole connections with chunk 15.8 | 0.6 |
| Command buffer size | `MAX_CMD_BUFFER 16384` (`cmd.c`) | `MAX_CMD_BUFFER 128*1024` | T1.2 uses the id capture (`command-buffer.txt`) | 0.6 |
| Cvar table size | `MAX_CVARS 1024` (`cvar.c`) | `MAX_CVARS 2048` | T1.4 uses the id capture (`cvar-limit.txt`) | 0.6 |
| Command tokenizer | `Cmd_TokenizeString` (`cmd.c`) | The same function body with an `ignoreQuotes` switch, off for `Cmd_TokenizeString`; ioquake3 adds `Cmd_TokenizeStringIgnoreQuotes` and `Cmd_Args_Sanitize` | None: `command-tokens.tsv` is valid for 1.32b. The two additions are not ported | 0.6 |
| Random seed | `srand(Com_Milliseconds())` when a server spawns (`sv_init.c`) | `Com_InitRand` seeds from system randomness at start-up (`common.c`), and `Com_RandomBytes` also asks the system | The harness injects the seed (`SQ3_SEED`) and turns system randomness off, so runs repeat. Where the seed is consumed differs: check before pinning any trace that depends on `rand()` | 0.6 |
| Config file of a dedicated server | `q3config.cfg` (`common.c`) | `q3config_server.cfg` (`Q3CONFIG_CFG` in `qcommon.h`) | Captures run with an empty home folder, so no config is read. The port writes `q3config.cfg` | 0.6 |
| Search path | Base path and home path | Adds the folder of the binary and further optional paths (`reference.log` lists them) | Captures set `fs_basepath` and `fs_homepath` to a private folder that links the nine id archives only | 0.6 |

### Phase 1 code

The differences below are why Phase 1's traces come from id's own files. All its tests use the id capture,
except `command-tokens.tsv`, where the two agree. Anything that runs these paths in an ioquake3 capture of a
later phase has to allow for them.

| Area | id 1.32b | ioquake3 |
| --- | --- | --- |
| Command buffer (`cmd.c`) | A `;` or line break inside a comment ends the line; a negative `wait` blocks for good | Comments are kept whole; a negative `wait` is ignored |
| `exec`, `echo` | `exec` prints the name as typed; `echo` ends with a space | `exec` prints the name with its extension; no space; adds `execq` |
| Setting a cvar (`cvar.c`) | Latch is checked before cheat protection; setting the current value leaves a latched value | Cheat protection first; setting the current value clears the latched one |
| Registering a cvar | `cvar_modifiedFlags` is unchanged for a new cvar; the player's value survives `CVAR_ROM`; an empty default keeps the player's mark | Always marks the flags; `CVAR_ROM` forces the default; an empty default takes over |
| `set`, `seta`, `setu`, `sets` | Only `set` takes several words; the others add their flag without marking it modified | All take several words, print the cvar when given none, and mark the flag |
| `toggle`, `cvar_restart`, limit | Two states, from the whole part of the value; removed cvars keep their slot; `MAX_CVARS` | A list of values, from the number itself; slots are used again; another message |
| Script parser (`q_shared.c`) | Lines in `/* */` and in quotes aren't counted; a token may have 1,023 bytes, and a longer one becomes empty | Both are counted; a longer token is cut |
| Paths | `COM_StripExtension` cuts at the first dot; a leading dot isn't an extension | Cuts at the last dot of the file name; a leading dot is one |
| Colour codes | Any character but `^` after a `^` | Only letters and digits |
| Info strings | Keys are removed in their exact case; exactly the limit is accepted; a big string drops empty values; `Info_Validate` allows control characters | Any case; refused; kept; refused. Other messages |
| Completion (`common.c`) | A match that is shorter than the shared text doesn't cut it | Fixed |
| Frame time (`common.c`) | A dedicated server always warns of a hitch | Only while a map runs |
| `VectorNormalize` (`q_math.c`) | Divides by the length | Multiplies by `1 / sqrt`, which rounds differently |

### Phase 2 code

Phase 2's traces also come from id's own `files.c` and `unzip.c`, whose behaviour the port follows. This list is
the part of it that is easy to get wrong.

| Area | id 1.32b |
| --- | --- |
| Search order | In one folder every PK3 comes before the loose files |
| Path length | `files.c` takes paths of up to 255 bytes (`MAX_ZPATH`). The 64 of `MAX_QPATH` is its callers' limit |
| Leading slash | One is dropped, so `/x` means `x` in the game's folders |
| Listing | Archives give files up to two folders further down, and match a folder by the start of its path |
| `fs_game` at a restart | The server's archive order is applied only when the files are opened again |
| Seeking in an archive | The offset counts from the start whatever the origin, and the result is the new position |
| Seeking in a loose file being read | Done twice (`streamed`), so an offset from the current position counts double. None of id's code seeks that way |
| Names of needed archives | An archive that isn't needed still adds a space |

### Phase 6 code

Phase 6's traces of protocol 68 come from id's own `msg.c`, `huffman.c`, `net_chan.c` and the connection code of
the client and server. Protocol 71 and IPv6 don't exist there, so `protocol-71.txt` comes from ioquake3 (D-13, D-15).

| Area | id 1.32b, protocol 68 | ioquake3, protocol 71 |
| --- | --- | --- |
| Bytes after the header (`cl_net_chan.c`, `sv_net_chan.c`) | Scrambled with the challenge, the numbers and the last command | Plain |
| Packet header (`net_chan.c`) | Number, then the client's port identifier, then the part | A checksum, `challenge ^ (number * challenge)`, before the part. A packet with a wrong one is dropped |
| `getchallenge` | One word | Adds the client's challenge and the game's name; a server refuses another game |
| `challengeResponse` | The challenge | Adds the client's challenge and the protocol. A reply with another client's challenge is ignored, and one without a protocol means 68 |
| `connectResponse` | One word | Adds the challenge, which the client checks |
| `infoResponse` | The server's facts | Adds `gamename`, `g_humanplayers` and `g_needpass`. `protocol` says 68 while the server takes both |
| Text in messages (`msg.c`) | `%` is replaced when reading | When writing too |
| Overflow of a message (`msg.c`) | Refuses the last four bytes; so does the port in both protocols, as readers can't tell | Counts the bits |
| Address text (`net_chan.c`) | `NET_AdrToString` has the port | Two functions, with and without; IPv6 in square brackets when it has a port |

### Phase 12 code: the OpenAL reference

ioquake3's OpenAL back end is the reference for spatial sound only, for comparison (D-12): `audio.py` plays
`four.dm_68` through it and T12.9 compares where the port places each sound, how fast it moves and how loud it is,
frame by frame (`OpenALPlacementTests.swift`). Everything else about sound is id's. What T12.9 found:

| Area | ioquake3's OpenAL back end (`snd_openal.c`) | The port in spatial mode |
| --- | --- | --- |
| Copies of one sound (`S_StartSound`, `snd_dma.c`) | No limit: every call that finds a free source plays | id's limits stay: no copy from the same entity within 50 milliseconds, no more than 4 at once (8 for the listener's entity); the director's rules are id's in both modes (T12.2). 24 of the recording's new sources are refused this way |
| How many sounds at once | 64 OpenAL sources on a Mac (`MAX_SRC`), shared with loops, music and streams; a new one takes the oldest of a lower priority | id's 96 channels, and a source of its own for each entity's loop |
| A sound that follows the listener's entity in a third-person view | Placed at the entity when it is far enough from the listener (`S_AL_HearingThroughEntity`'s `THIRD_PERSON_THRESHOLD_SQ`) | Played at the listener, as id did; no ioquake3 value is taken but the six named distance and Doppler constants (audit A12.4) |
| A sound the listener's entity makes at a fixed point | Placed at the point; only a sound that follows the listener's entity is heard from the head (`S_AL_HearingThroughEntity`) | The same (`SoundPlacement.listenerFixed`). Classic mode plays it at the listener at full volume, as id's `S_Respatialize` does every sound of the listener's entity |
| Fading beyond `s_alMaxDistance` (`S_AL_ScaleGain`) | Worked out when a sound starts, and again each frame only for a sound that follows its entity or a loop: a sound at a fixed point keeps the gain it started with as the listener moves | Every sound's whole fade each frame, as id recomputed its volumes at each respatialisation |
| A loop's first frame (`S_AL_SrcUpdate`, `S_AL_SrcSetup`) | `S_AL_SrcSetup` puts the new source back at the world's origin, standing still, after `S_AL_SrcLoop` placed it: the loop sounds from (0, 0, 0) until the next frame | Placed at its entity from the first frame |
| A real loop's volume | `s_alGain` × `s_volume`, as every source | id's 90 out of 127 for a real loop (`S_AddLoopSounds`), times `s_volume` |
| When a sound ends | When OpenAL says the source stopped, on the audio device's clock | When id's mixer has painted it (the director's release); PHASE lets the sound finish. Which sounds are alive in a frame differs, so T12.9 compares only the sources both have, and requires every new one |
| `Invalid operation` warnings | Apple's OpenAL reports some at run time, between 15 and 18 in the recording, with or without the capture | No OpenAL |

## Where the port departs from id on purpose

Each is a fault or undefined behaviour in id's code, and each has a test or a comment where it is made.

| Area | id 1.32b | The port |
| --- | --- | --- |
| Config line of 1,024 bytes or more (`cvar.c`) | Cut short, which joins it to the next line | Left out, with a warning |
| Info string of exactly 1,024 or 8,192 bytes (`q_shared.c`) | Accepted, and overruns its buffer by one byte | Refused as too long |
| Key-up commands (`cl_keys.c`) | Print the address of the C library's `time` function | Print the event's time |
| ctrl-E on a short line (`cl_keys.c`) | The scroll position goes below zero | Stops at zero |
| ctrl-V inside pasted text (`cl_keys.c`) | Pastes again, without end | Dropped |
| `cvar_restart` (`cvar.c`) | Breaks the hash chain of a removed cvar, so others with the same hash are lost | Only the removed cvar is gone |
| `set` with empty words (`cvar.c`) | Measures one byte past the empty word | Counts it as empty |
| Number text (`cvar.c`) | `atof` and `atoi` of the platform: some read `0x10`, `inf` and `nan`, and overflow differently | Decimal only, and whole numbers stop at the 32-bit limits |
| Float to integer out of range | Undefined in C; the x86 builds gave the lowest integer | The x86 result |
| `AngleSubtract` (`q_math.c`) | Loops for ever on a huge or infinite angle | Stops |
| `Com_Filter` with an unclosed `[` (`common.c`) | Reads past the pattern | The pattern ends there |
| `Cvar_Set2` (`cvar.c`) | Prints every call when `developer` is set | Silent |
| Damaged archive (`files.c`, `unzip.c`) | Left out in silence; a file's CRC-32 is never checked | Left out with a warning; a wrong CRC-32 or size is an error |
| ZIP64, encrypted and multi-part archives (`unzip.c`) | Misread | Refused |
| Saved files (`files.c`) | Anywhere `fs_homepath` points, through links too | Never among the player's data, and never through a link |
| `fs_game` (`files.c`) | Any text, so a server could name a path | The name of one folder |
| Asking whether a file exists (`files.c`) | Doesn't refuse `..` | Refuses it like every other call |
| `q3key` (`files.c`) | Refused only in lower case | Refused in any case |
| Seeking past 65,535 in an archive (`files.c`) | Fatal error | Works |
| `fdir` (`unix_shared.c`) | Lists `.` and `..`, and follows a link back to its own folder | Neither |
| Demo build's limits (`fs_restrict`, `files.c`) | Plays with the demo's `pak0.pk3` only, and checks `productid.txt` | Not ported: the port needs the full game |
| `fs_copyfiles`, `fs_debug` (`files.c`) | Copy from a CD; trace every open | Not ported |
| Fake checksum (`files.c`) | Meant to spoil a tampered client's proof; its `random()` makes it zero almost always | Not ported |
| Map with a node twice in its tree (`tr_bsp.c`, `cm_load.c`) | Loops or overruns the stack | Refused |
| Bad numbers in a map or model (`tr_bsp.c`, `cm_load.c`, `tr_model.c`) | Mostly used unchecked | Refused, with the file, section and offset |
| A surface's fog in a map without fogs (`tr_bsp.c`) | Looks past the end of its list of fogs | Keeps id's number in the sort key, so the draw order is id's, but nothing is fogged |
| TGA with a colour map, of 16 bits or of another type (`tr_image.c`) | Stops the game | The image is missing, with a warning |
| JPEG (`tr_image.c`, `jpeg-6`) | For greyscale the alphas are written past the end of the picture; damaged data gives a partly wrong picture or stops the game; progressive files stop the game | Greyscale and progressive files work, the latter through ImageIO; a damaged file is refused |
| PCX and BMP images, MD4 models (`tr_image.c`, `tr_model.c`) | Read | Not ported: the game has none |
| Sounds (`snd_mem.c`) | More than two channels or 16 bits are misread; a chunk longer than the file is read past its end | Refused |
| Lower levels of a model (`tr_model.c`) | A damaged one stops the loading, and the full model isn't read; one of another type makes the model fail | Left out with a warning. Without the full model there is no model |
| Frames of a model's surface (`tr_model.c`) | A count that differs from the model's is only a warning | Refused |
| More than 8 stages in a material (`tr_shader.c`) | Writes past its arrays | The material is unusable, with a warning |
| More than 4 `tcMod` in a stage (`tr_shader.c`) | Stops the game | The material is unusable, with a warning |
| `rgbGen const` with numbers missing (`tr_shader.c`) | Whatever was on the stack | 0 |
| `tcMod` with numbers missing (`tr_shader.c`) | Keeps what the last material left in that place | Does nothing |
| A path that is too long in a script (`tr_shader.c`) | Cut, with a message | Cut without one |
| Skin with an unclosed quote (`tr_image.c`) | Reads past the file | The quote ends with the file |
| Temporary capsule model (`cm_load.c`) | `CM_ClipHandleToModel` refuses the handle that `CM_TempBoxModel` gave for it, so the game stops | Can be traced against, and for point contents counts as its box |
| An entity whose number or place in the game's memory is outside it (`sv_game.c`, `sv_world.c`) | Reads and writes wherever the address falls | The call ends with an error |
| An entity's size of 255 or more, below 1, or not a number, packed for clients (`sv_world.c`) | Converted to an integer as it is, which C leaves undefined | Kept to 1 to 255 |
| The type and sign bits of a trace's plane (`cm_load.c`, `cm_trace.c`) | A box's planes have their axis as type on both sides; a turned part keeps those of the plane before it was turned, and a curve those the last plane left | Worked out from the plane's normal (`PlaneTypeForNormal`, `SetPlaneSignbits`). Only the bot code copies them, and nothing reads them |
| A curve that needs more than 129 columns or rows (`cm_patch.c`) | Writes past its grid | The map is refused |
| A curve's cell without a plane (`cm_patch.c`) | Looks for an edge's plane in front of its list, nearly always at zeros | The edge has no plane |
| A facet with more than 26 borders (`cm_patch.c`) | Prints an error and writes past its list | All are kept |
| Tree of a map (`cm_trace.c`, `cm_test.c`) | Followed by recursion, so a deep one uses up the stack | Followed with a list in the workspace, in the same order |
| Trace that hits nothing with a plane, against a turned model (`cm_trace.c`) | The zeros of the plane's normal are turned too, and some become −0 | There is no plane |
| `CM_ClusterPVS` with a cluster that the map doesn't have (`cm_test.c`) | The caller reads past the row | Never seen |
| Area portal that is refused (`cm_test.c`) | Stops the game with the count already changed | The connections stay as they were |
| `CM_AreasConnected` with an area that is too large (`cm_test.c`) | Stops the game | Not connected |
| Bytecode with an unknown instruction, a branch out of the program, or a frame that isn't whole words (`vm.c`) | Loaded; what happens then depends on the build | Refused, with the place in the file |
| Memory that a program asks for (`vm.c`) | As much as the header says | 64 MB at most |
| Words read across the end of a program's memory (`vm_interpreted.c`) | Reads the engine's memory | Zeros |
| Bad jumps, and an operand stack that is too full or empty (`vm_interpreted.c`) | Checked only in debug builds | Always end the call with an error |
| Integer divided by zero (`vm_interpreted.c`) | Stops the engine | Ends the call with an error |
| `BCOM` (`vm_interpreted.c`) | The interpreter keeps the result of `~` in the wrong place; `vm_x86.c` has it right | As `vm_x86.c`. The retail modules never use it |
| `CVFI` of a number that no `int` holds (`vm_interpreted.c`) | Undefined in C; x86 gives `0x80000000` | `0x80000000` |
| Program stack after an error in a module (`vm.c`) | Stays where it was | Goes back to where the call found it |
| A module and the engine that call each other without end (`vm.c`) | Uses up the engine's stack | Ends with an error after 8 calls |
| Addresses in system calls (`sv_game.c`, `cl_cgame.c`, `cl_ui.c`) | Only the start is masked, so a size can reach past the memory | The whole range must be inside, or the call ends with an error |
| Answer of the `strncpy` system call | An address of the engine, cut to 32 bits | The address in the module's memory |
| `vm_game`, `vm_cgame` and `vm_ui` at 2 (`vm.c`) | Makes x86 code while loading | Runs Swift that was made from the same file before the engine was built (D-16) |
| Messages while a module is loaded, and `vminfo` (`vm.c`) | Tell how much of the hunk is used, and say `compiled on load` | There is no hunk, and it says `translated` |
| Messages and packets that end too early (`msg.c`, `net_chan.c`) | Read past their end, then count as too short | An error at the place. Text ends with the message, as in id's code |
| Number of fields in an entity's or player's change (`msg.c`) | Used unchecked, so it reads past the table | Refused when the table is shorter |
| Compressed packet (`huffman.c`) | Goes on with zeros or whatever follows when the data ends; a spare last byte holds what was on the stack | Stops there, and at the size the caller allows; the spare byte is zero |
| Key of the user commands (`cl_input.c`, `sv_client.c`) | The client hashes the last command as it was read, the server as it was sent. With a `%` or a byte above 127 in it, the server misreads the movement | Both hash it as it was read |
| Message that waits for a long one (`sv_net_chan.c`) | Goes out only when the next long message ends, if `SV_Netchan_Transmit` itself sent the last part | Goes out right after that part |
| `Netchan_TransmitNextFragment` with nothing to send (`net_chan.c`) | Sends an empty part | Does nothing |
| A number with long codes at the very end of a message (`msg.c`) | The check is for four bytes, but the codes can take more, so it writes past the buffer | The message has overflowed |
| A short message while a long one is going out (`net_chan.c`) | The long one's last state stays, so more parts of it seem due | The long one is given up. The callers send all of it first, as id's do |
| Port identifier over 65,535 in `connect` (`sv_client.c`) | Never matches the 16 bits that the client's packets have | Cut to 16 bits, so it does |
| Packet outside a connection that only the other end gets (`cl_main.c`, `sv_main.c`) | Falls through to a message in the log | Isn't read as one |
| Game state that overflows (`sv_client.c`) | Sent cut short | Not sent, with a warning |
| More moves announced than a packet holds (`sv_client.c`) | Read past the end of the message, as zeros or what the buffer held | Reading stops at the last whole move |
| Illegible client message (`sv_client.c`) | id's debug builds drop the client; its release builds, which shipped, go on | As the release builds |
| Delta asked for from a frame of the last level (`sv_snapshot.c`) | Read from the entity store `SV_SpawnServer` has just made anew and zeroed, so the delta is against entities the client never had | Against the frame's own entities, which every frame keeps. id's client never asks for one |
| Trajectory of an unknown kind (`BG_EvaluateTrajectory`, `BG_EvaluateTrajectoryDelta`, `bg_misc.c`) | Stops the game with `Com_Error` | Its base for the position and no speed; the game only makes the six kinds |
| Item index past the list, or an ammunition or item number out of range (`BG_CanItemBeGrabbed`, `BG_FindItemFor*`, `bg_misc.c`) | Stops the game with `Com_Error`, or reads past the array | Not grabbable, not found (`nil`), or 0 and the empty item |
| `pmove_fixed` with `pmove_msec` under 1 (`Pmove`, `bg_pmove.c`) | Loops for ever; the game clamps the cvar to 8 to 33 first | Steps of 1 ms |
| Movement debug prints (`pm->debugLevel`, `bg_pmove.c`) | Printed with `Com_Printf` | Left out: they are a developer's aid with no effect on the move |
| `gamedate` of the native game module (`G_InitGame`, `g_main.c`) | `__DATE__` of the build | `Sep 30 2002`, the retail bytecode's, so that both modules print and set the same |
| Referenced archives with the native game module (`SV_InitGameProgs`, `sv_game.c`) | Loading `vm/qagame.qvm` references `pak8.pk3`; with a native library id's engine loads no file and references none | The same: `vm_game 0` references no archive for the game module. The native module's comparison test leaves `sv_referencedPak*` out |
| A `%` at the very end of a format (`vsprintf`, `bg_lib.c`) | Reads past the format | Stops there |
| A backslash at the very end of a map's text (`G_NewString`, `g_spawn.c`) | Skips the terminating zero, so the copy runs on into what the pool holds next | Ends the copy |
| The native module's memory pool (`G_Alloc`, `g_mem.c`) | 256 KB that the module's text lives in | Text is Swift values; only the bytes id's pool would hold are counted, so it runs out where id's does |
| An address with fewer than four numbers (`G_FilterPacket`, `g_svcmds.c`) | The parts it doesn't read are whatever the stack held | 0, so `10.1:27960` is `10.1.0.0` |
| `vote` with no word (`Cmd_Vote_f`, `g_cmds.c`) | Tests the word's second byte, past its end, which is whatever the stack held | 0, so the vote is no |
| The flags' status at the start of capture the flag (`Team_InitGame` and `Team_SetFlagStatus`, `g_team.c`) | Setting the red flag's status while the blue one's is still -1 reads `ctfFlagStatusRemap[-1]`, the byte before the table | `?` for that byte. The next call, for the blue flag, replaces the string before any client is sent it |
| A server message that ends too early (`cl_parse.c`) | Reads on past its end | Stops the level with id's message for reading past the end |
| A download for another game's folder (`cl_parse.c`) | Written wherever the name points | Kept in memory and saved under the game's saved folder; one for another game's folder isn't saved |
| Clearing the sound buffer when the files restart (`FS_ConditionalRestart`, `files.c`) | A side effect of reading the CD key, which the port has no use for | Done by the client itself, at the same moment |
| Room left on the hunk, told to a module (`cl_cgame.c`, `cl_ui.c`) | What the hunk has left | A constant: what id's default 56 MB hunk has after a map is loaded |
| A `tinfo` row past the overlay's 32, or for a client outside 0 to 63 (`CG_ParseTeamInfo`, `cg_servercmds.c`) | Written past the overlay's arrays | Skipped |
| Freeing a local entity that isn't active (`CG_FreeLocalEntity`, `cg_localents.c`) | Stops the game | Nothing happens |
| A command too old to keep, in the disconnection icon (`CG_DrawDisconnect`, `cg_draw.c`) | Reads an uninitialised command | Reads as empty, so nothing is drawn |
| The direction of `EV_BULLET_HIT_FLESH` (`CG_EntityEvent`, `cg_event.c`) | An uninitialised vector, which `CG_Bullet` doesn't use for flesh | Zero |
| Texture storage (`Upload32`, `tr_image.c`) | Asks OpenGL for the format `r_texturebits` picks: 16-bit, 32-bit or the driver's | The same format is chosen and recorded, but every texture is 8-bit RGBA; one without alpha reads alpha as 1 |
| `GL_CLAMP` (`R_CreateImage`, `tr_image.c`) | Blends a clamped texture's edge with the border colour, which `R_CreateFogImage` says is not what it wants; many drivers of the time clamped to the edge instead | Clamps to the edge (`TextureSamplers.clampAddressMode`), the owner's call of 15 Dec 2026 |
| Hardware gamma (`R_SetColorMappings`, `tr_image.c`) | Uses the display's gamma ramp when the driver has one, and bakes gamma into textures when not | The final pass is the ramp (design doc 10.7), so textures never hold gamma |
| A texture that fails to upload (`R_CreateImage`, `tr_image.c`) | Takes a slot in `tr.images` before the error, which ends the level | Takes none; the level still ends |
| Trilinear filtering on a Voodoo (`GL_TextureMode`, `tr_image.c`) | Refused | There is no Voodoo |
| A stage's OpenGL state (`GL_State`, `tr_backend.c`; `GL_TexEnv`, `tr_shade.c`) | Set before each pass | Blend, alpha test and the second texture's combination pick a render pipeline (`PipelineKey`), compiled when materials are registered; depth writing and testing pick one of six depth states made at setup. The results are OpenGL's, including no depth writes while the test is off (T9.3) |
| The back end's fast paths (`ComputeStageIteratorFunc`, `tr_shader.c`) | Draws vertex-lit and lightmapped two-texture materials by their own routines when `r_ignoreFastPath` is 0 | The choice is made and recorded as id's, but every material draws through the one path, as id's default `r_ignoreFastPath 1` does |
| Films in stages (`videoMap`, `tr_shader.c`) | `CIN_PlayCinematic` starts the film when the material is made | `MaterialRegistry.startCinematic` asks the client, and no film plays until it is set |
| A `tcMod` with missing parameters, or an unknown one (`ParseTexMod`, `tr_shader.c`) | Takes a slot anyway, and the slots (`texMods`) are never cleared, so it does whatever an earlier shader's modifier in that stage and slot did, with any numbers it did read written over it | Does nothing and ends the stage's modifiers, as a cleared slot (`TMOD_NONE`) would. No retail shader has one |
| The noise table (`R_NoiseInit`, `tr_noise.c`) | Filled from the C library's `rand` after `srand(1001)`, so it differs between builds | The generator of the C library id's Windows build linked (`WindowsRandom`), the one most players ran |
| `myftol` (`tr_local.h`, `tr_shade_calc.c`) | Rounds to nearest in the Windows build (x87 `fistp` in the default mode), truncates in the others | Truncates, as id's portable C does; the stage maths' tests allow one step of a byte (render-parity policy (b)) |
| The stage maths (`ComputeColors`, `ComputeTexCoords`, `tr_shade.c`) | Worked out on the CPU for each pass | On the GPU by `stageVertices` (`Shaders/Stage.metal`), compiled without fast maths and with id's double-precision turbulence index carried exactly; `StageMaths` is the Swift reference, equal to id's bit for bit, and the kernel is within 1/255 and 10⁻⁴ of it (T9.4). Fog's colours and coordinates are Phase 11's |
| The render thread (`R_SyncRenderThread`, `tr_cmds.c`; `RB_ExecuteRenderCommands`, `tr_backend.c`) | With SMP, a second thread runs the back end | One thread: `RE_EndFrame` plans the frame's commands (`FramePlanner`) and encodes them (`FrameEncoder`), and the GPU runs behind; a film's frame still leaves the open batch undrawn, as id's sync does |
| A film's texture (`RE_UploadCinematic`, `tr_backend.c`) | Gives the `*scratch` image a new size with `qglTexImage2D` in place | Makes a new texture of the new size and keeps the old one until the frames that read it have finished; frames of the same size are copied into the same texture |
| JPEG screenshots (`SaveJPG`, `jcapimin.c` and the rest of `jpeg-6`) | id's own JPEG encoder at quality 95 | ImageIO's encoder at 0.95: the pixels are the same before encoding, the file is not byte for byte id's |
| Two screenshots in one frame (`R_TakeScreenshot`, `tr_init.c`) | Both name the one static buffer, so both read back to the last name | The same: only the last file is written |
| Drawing every image at `RE_EndRegistration` (`RB_ShowImages`, `tr_backend.c`) | Draws each image once so the driver loads it | Not done: textures are resident when they are made |
| Errors inside a renderer call (`ri.Error`) | Jump straight out of the call | The `SceneRenderer` calls don't throw: the renderer keeps the error (`takeError()`) and the client raises it at the end of the frame or the registration it happened in |
| A font without its file (`RE_RegisterFont`, `tr_font.c`) | Leaves the caller's `fontInfo_t` as it was | `registerFont` returns `nil` and the client writes nothing |
| A face of more than 64 points (`ParseFace`, `tr_bsp.c`) | Keeps 64 points but all its triangles, which then read past the points | Keeps 64 points and the triangles that name only those |
| Stitching a patch's backwards span (`R_StitchPatches`, `tr_curve.c`) | Takes the span's error from one place past its table, whatever lies there | 0 |
| The light grid's last point on an axis (`R_SetupEntityLightingGrid`, `tr_light.c`) | The filter reads one step past it, outside the grid | Reads zeros, which the filter skips as unlit |
| A map with one lightmap (`R_LoadLightmaps`, `tr_bsp.c`) | Makes a second one from the bytes after the first, a hack its comment says covers maps turning up fullbright | One lightmap. No retail map has only one |
| Lightmaps (`R_LoadLightmaps`, `tr_bsp.c`) | One 128 × 128 texture each, clamped to its edge | Each is still made and named as id's (`*lightmap0` onwards), but the texture cache packs them into atlas pages of up to 2,048 × 2,048 (`LightmapAtlas`, design doc 10.1); the fragment stage clamps a lightmap's coordinates to its own texel centres before moving them into its cell, which is what clamping to its edge gave, so no neighbour bleeds in. On q3dm1 the pixels are a texture each's within 1/255, about 20 channels in a million differing by one |
| Patches (`R_SubdividePatchToGrid`, `tr_curve.c`; `RB_SurfaceGrid`, `tr_surface.c`) | Subdivided at load, tessellated at each level of detail as a batch is drawn | The same, on the CPU into the frame's buffers: the level of detail depends on the view, so nothing is kept between frames |
| A frame's draw surfaces past `MAX_DRAWSURFS` (`R_AddDrawSurf`, `R_SortDrawSurfs`, `tr_main.c`) | The index wraps, and a view that crosses the end is sorted as it lies, past the end of the array | The same ring, but a view that crosses its end is moved to the start before sorting, so it is sorted in one piece |
| Clearing a view (`RB_BeginDrawingView`, `tr_backend.c`) | `glClear` of depth, and of colour with `r_fastsky`, inside the view's scissor | One triangle over the view at depth 1 (`ViewClear.metal`), because a Metal pass clears only its whole target |
| Drawing the world (`R_RenderView`, `tr_main.c`; `RB_RenderDrawSurfList`, `tr_backend.c`) | One thread, or the back end on a second with `r_smp` | With `com_parallel 1` the leaf marking and the culling of the walk's surfaces are split into ranges that run at once, and the frame's last long render pass is recorded in up to four pieces at once (Metal 4's suspending and resuming encoders); the draw list and the pixels are the same as with `com_parallel 0` (T10.7) |
| `r_speeds` (`R_PerformanceCounters`, `tr_cmds.c`) | Counts overdraw with the stencil buffer, models, and flares | Models' culls and flares are counted as id counts them. Overdraw (`dc`) prints 0: counting it would need a stencil pass over every surface, which the stencil of volume shadows (D-18) doesn't give |
| A negative skin number (`R_AddMD3Surfaces`, `tr_mesh.c`) | `skinNum % numShaders` keeps the sign, and the surface's material is read from in front of its list: whatever bytes lie there | Wrapped into the list (−1 is the last material). No retail game code sets a negative skin number; the trace uses 0 to 4 |
| MD3 vertex colours (`RB_SurfaceMesh`, `tr_surface.c`) | Never written: a model stage that asks for vertex colours gets whatever the previous surface left in `tess.vertexColors` | White, which is what a stage reading them can rely on. No retail model's shader asks for `rgbGen vertex` |
| A model with a level missing (`RE_RegisterModel`, `tr_model.c`) | Levels are read coarsest first. A missing file is skipped and not counted, so its slot stays empty while the count of levels shrinks: with the base file and `_2` but no `_1`, or `_1` and `_2` but no base file, drawing the model at its empty level reads a null pointer. Only when a finer level fails to load are the levels below it filled, from that failed, empty one | Every level from 0 to the coarsest file that loaded exists; one without a file of its own, or below one that failed, repeats the next coarser level that loaded. With no gaps, the levels and their count are id's; every retail model has none |
| Skeletal models (`R_LoadMD4`, `tr_model.c`) | Loaded and drawn by `RB_SurfaceAnim` | The version is checked with id's message, then the model is a bad one, with a message that the renderer doesn't draw skeletal models. No retail file is an MD4 |
| Vertex deforms (`RB_DeformTessGeometry`, `tr_shade_calc.c`) | Run on the CPU over `tess` before every stage | Deforms up to the last that rebuilds quads (`autosprite`, `autosprite2`, `text`) run on the CPU as id's; the rest run in the `deformVertices` kernel before the stage kernel (design doc D-19). `DeformMaths` is equal to id bit for bit on `assets-deforms.txt`; the kernel is equal to `DeformMaths` on Apple silicon (`DeformKernelTests`) |
| Dynamic lights on deformed surfaces (`ProjectDlightTexture`, `tr_shade.c`) | Read the deformed points from `tess` | The light passes run the GPU's deforms through `DeformMaths` on the CPU to get the same points, since the kernel's results stay on the GPU |
| Rail and lightning colours (`DoRailCore`, `DoRailDiscs`, `tr_surface.c`) | Alpha never written: whatever the last surface left in `tess.vertexColors` | 255. The retail rail and lightning shaders add their colour and never read alpha. `assets-deforms.txt` starts id's points at 255 so the rows compare |
| A model that failed to load (`RB_SurfaceAxis`, `tr_surface.c`) | Drawn as a 16-unit red, green and blue axis in OpenGL lines | Nothing is drawn; the model's warning is printed as in id |
| Beams (`RB_SurfaceBeam`, `tr_surface.c`) | Drawn straight to OpenGL, red and added, with the culling the last material left | Drawn as a pass of its own with no culling. As in id, the beam sits around the world's origin, not its own. No retail code makes a beam |
| Cloud coordinates (`R_InitSkyTexCoords`, `tr_sky.c`) | One table, made when a sky shader is parsed: every sky uses the last sky parsed's cloud height | Each sky uses a table for its own height. A retail map parses one sky. `assets-sky.script` runs each sky's steps before the next sky is parsed |
| Sky box culling (`DrawSkySide`, `tr_sky.c`) | Drawn with whatever culling the last batch left | No culling: the box faces the viewer either way |
| Cloud colours (`FillCloudySkySide`, `tr_sky.c`) | Never written: whatever the last surface left in `tess.vertexColors` | White. Retail sky stages don't read vertex colours |
| Fog without a visible side (`RB_CalcFogTexCoords`, `tr_shade_calc.c`) | `fogDepthVector` is never set, and every point's depth is read from it | Every point is inside the fog (depth coordinate 31/32), as id's comment says it meant. `idcapture.py` sets the vector to zero, which gives the same |
| Fog cut at the surface (`RB_CalcFogTexCoords`) | `1/32 + 30/32 · t / (t − eyeT)` in double | The Swift reference works in double; the stage kernel in float, within 10⁻⁴ (T11.4) |
| Portal surfaces (`R_MirrorViewBySurface`, `tr_main.c`) | Any surface sorted as a portal, on the world or an entity | World surfaces only: every retail mirror and camera portal is world geometry. An entity's portal surface is drawn as a surface, with no view through it |
| Curved portal surfaces (`SurfIsOffscreen`) | Tessellated at the level of detail the curve is drawn at | Taken at their finest level. The test only asks whether any point is on the screen, and the finest level holds every point of the coarser ones |
| Portal clipping plane (`RB_BeginDrawingView`, `tr_backend.c`) | `glClipPlane` in eye space, the plane turned into the view's frame | The same plane in world space, written per vertex to Metal's `[[clip_distance]]` and cut per pixel: the same pixels are kept |
| Map flares (`RB_SurfaceFlare`, `tr_surface.c`) | Compiled empty (`#if 0`): `RB_AddFlare` is never called, so no flare is drawn whatever `r_flares` says (it defaults to 0) | With `r_flares 1` each flare surface calls `RB_AddFlare`, as the commented-out code would have. The default, 0, draws as id did. Dynamic lights' flares (`RB_AddDlightFlares`) stay off, as id's call is commented out |
| Flare depth test (`RB_TestFlare`, `tr_flares.c`) | `glReadPixels` of the depth under the flare as the view is drawn, stalling until the GPU catches up; the flare fades by the answer in the same frame | A one-pixel quad 24 units nearer than the flare, drawn without colour into a visibility-result buffer; the next frame fades the flare by the answer (doc D-17), and waits for the previous frame's GPU work only when `r_flares` is on. A flare first seen starts one frame later. `assets-flares.txt` checks the rest against id's code with the answers given in the same frame |
| Flare quads' depth (`RB_RenderFlares`) | `qglOrtho` from −99,999 to 99,999, so each flare is drawn half way into the depth range | The same: depth 0.5, tested against the view's depth with the flare material's test |
| Volume shadows (`RB_ShadowTessEnd`, `RB_ShadowFinish`, `tr_shadows.c`) | OpenGL's stencil with `GL_INCR`/`GL_DECR`, colour writes off, two passes with `GL_BACK` then `GL_FRONT` culled | The depth target's 8-bit stencil (D-18) with clamped increment and decrement, a pipeline that writes no colour, and the same two passes. The darkening quad is drawn where the stencil is not 0, as id's |
| Debug views (`DrawTris`, `DrawNormals`, `tr_shade.c`) | OpenGL's line modes over `tess` after each batch, at depth range 0 to 0 | Metal's line fill mode over the batch's points and a line list of the normals, at the nearest depth. Lines are one pixel wide in both, but which pixels a line covers is the GPU's rule, so the outlines are not compared pixel for pixel |
| Video stages (`R_BindAnimatedImage`, `tr_shade.c`) | `ri.CIN_RunCinematic` and `ri.CIN_UploadCinematic` each time a video stage is bound | The planner calls the scene renderer's `runCinematic` for the stage's film and copies a new frame before the stage's pass. The client plays no films until chunk 13.5, so until then video stages show their scratch texture |
| Free channels (`S_ChannelMalloc`, `S_ChannelFree`, `snd_dma.c`) | The free list is threaded through each free channel's first field, overwriting its allocation time | The free list is an array of channel numbers, taken from the end as id takes its head; a free channel's time is never read |
| Reads past the playing channels (`S_StartSound`) | Its copy check indexes `ch[i]` while moving `ch`, so it reads every second channel and then into `loop_channels`; when no channel can be stolen it reads `loop_channels[0]` and walks the loop channels | Kept on purpose: the director reads the loop channels as if they followed the playing ones, in declaration order (`slot`), so copies and steals come out as id's (T12.2 `director-script.txt`) |
| Loops for entities out of range (`S_AddLoopingSound`, `S_AddRealLoopingSound`, `S_StopLoopingSound`) | Write `loopSounds[entityNum]` without a check | Ignored; an entity's position out of range reads as the origin |
| `S_StartSound: handle %i out of range` and the loops' warnings | `Com_Printf( S_COLOR_YELLOW, ... )` passes the colour as the format, so only `^3` is printed | Kept: the director's notice is `^3` |
| Distance falloff (`S_SpatializeOrigin`) | Each respatialisation scales a channel's volumes by its distance: full within 80 units, then 0.0008 less a unit | Each frame the PHASE output sets every placed source's gain to its mode's curve for its distance from the listener: id's line in classic mode, ioquake3's OpenAL curve in spatial mode (D-12). The design doc planned an envelope distance model instead, but PHASE takes at most 16 envelope segments and none of its curve shapes follows an inverse distance, so the spatial curve can't be held within T12.3's 0.001 that way; the mixers' envelopes are flat |
| A channel freed by the mixer (`S_ScanChannelStarts`) | Freed once all its samples are painted, which on the Mac is up to 8,192 samples before they are heard; the painted samples play out from the buffer | The director releases the channel at the same time, and the output lets the channel's PHASE event play to its end; only replacing the channel or stopping everything cuts it, as id's overwrite and cleared buffer did |
| Looping sounds (`S_AddLoopSounds`) | Loops of the same sound are merged into one stereo loop channel each frame, their volumes added and capped at 255 | Each entity's loop is its own PHASE looping event on its own source, so PHASE places it; volumes are not capped. The director still makes id's loop channels, and T12.2 compares them |
| Loop Doppler (`S_AddLoopingSound`, `snd_mix.c`) | The mixer steps through a loop at its Doppler scale, the squared distance a second later over 100 times the squared distance now, used only above 1, so in practice almost never | Classic mode plays id's scale as the loop's rate. Spatial mode uses OpenAL's formula with ioquake3's factor 1 and speed 9,000 units a second, the listener at rest as ioquake3 kept it (D-12) |
| Music file (`S_StartBackgroundTrack`) | Opened and streamed from disk as it plays | Read whole from the game's files when it starts, then handed out in id's pieces of at most 30,000 bytes, so the samples, their mixer times and the messages are id's |
| Music volume (`S_UpdateBackgroundTrack`) | Baked into the samples as they are read, up to 16,384 samples (0.74 s) before they are heard | The samples go in at full volume and the smoothed volume is the music group's gain, so a change of `s_musicvolume` is heard at once (doc 12.6) |
| Music in an unusual format | A WAV that isn't 8- or 16-bit mono or stereo makes the update loop forever, since the mixer adds none of its samples | Refused when it starts, with a warning |
| Streamed samples (`s_rawsamples`) | Music and cinematic sound share one ring of 16,384 samples | Each plays on its own PHASE push stream, the music in its own group; their times still follow id's `s_rawend` |
| Sound variables (`S_Init`) | `s_separation`, `s_khz`, `s_mixahead`, `s_mixPreStep`, `s_show` and `s_testsound` set the software mixer | Made with id's defaults and flags so scripts still set them, but unused: PHASE mixes. The port adds `s_spatialMode` (latched, applied at `snd_restart`), `s_occlusion`, `s_reverbLevel` and `s_reverbPreset` (D-12) |
| `s_volume` | Scales each channel's volumes as it is mixed | The effects group's gain; music and streamed samples ignore it, as id's mixer did |
| `s_list` (`S_SoundList_f`) | Lists each sound's length, compression and residency, then the sound memory free | Every sound shows as 16-bit and resident, which they are; the free-memory line is left out, since PHASE holds the samples. The command keeps id's name, `s_list` |
| `s_info` (`S_SoundInfo_f`) | Prints the DMA buffer's address | Prints the output's mode instead |
| Losing the focus | DirectSound and the Mac's back end kept playing | The game is silent while it hasn't the focus (doc 12.6) |
| Output device changes | The sound card was chosen at start | PHASE plays to the current device; if its engine stops rendering, the output starts it again, at most once a second |
| Walls (design doc 12.7) | Sound passed through walls | In spatial mode with `s_occlusion 1` the world's solid brushes (the first model's, `CONTENTS_SOLID`) block sound: each becomes a closed mesh, and all of them one concrete PHASE shape in one occluder. Doors and platforms don't block |
| Reverb (design doc 12.8) | None | Spatial mode sends placed sounds to PHASE's early reflections and late reverb, at `s_reverbLevel` (0 to 1), in the room `s_reverbPreset` names (medium room by default). Sounds at the listener, music and streamed samples stay dry |
| Pan in classic mode (`S_SpatializeOrigin`) | Each channel's left and right volumes: the listener's right vector against the sound's direction, `s_separation` aside | PHASE has no per-source left and right volume, so classic mode uses its channel-based panner instead of binaural sound: plain speaker panning by direction, with id's falloff on each source's gain, no reverb and no walls |
| Mixing (`S_PaintChannels`, `snd_mix.c`) | id mixes channels into the DMA buffer each update | The director keeps id's channel book-keeping and its painted time and sends `AudioCommand`s to PHASE, which mixes (doc D-12) |
| Renderer variables (`R_Register`, `tr_init.c`) | Each sets up OpenGL, the window or a debugging aid of the back end | All 93 are made with id's defaults (its Linux build's, as the client's are, except `r_smp`, 1 as in id's Mac build on a machine with more than one processor) and flags, so scripts and menus still set them. These are made but unused, since Metal, the app's window or the port's own back end replace what they set: `r_glDriver`, `r_allowExtensions`, the five `r_ext_*`, `r_colorbits`, `r_depthbits`, `r_stencilbits`, `r_stereo`, `r_mode`, `r_customwidth`, `r_customheight`, `r_customaspect`, `r_displayRefresh`, `r_ignoreGLErrors`, `r_inGameVideo` (read by the client, not the renderer), `r_drawSun`, `r_dlightBacks`, `r_finish`, `r_swapInterval`, `r_primitives`, `r_showImages`, `r_debuglight`, `r_debugSort`, `r_printShaders`, `r_saveFontData`, `r_showSmp`, `r_skipBackEnd`, `r_measureOverdraw`, `r_norefresh`, `r_ignore`, `r_showcluster`, `r_verbose`, `r_logFile`, `r_debugSurface`, `r_nobind`, `r_clear`, `r_drawBuffer`, `r_maxpolys` and `r_maxpolyverts` (the scene's lists keep id's minimums, 600 and 3,000). `gfxinfo` still prints `r_primitives`, `r_finish` and `r_mode` |
| `r_ext_texture_env_add` | Off by default on Linux, on on the Mac; when off, `CollapseMultitexture` never folds two stages whose second is added | The port folds them whatever it says, as id's Mac build did by default |
| `r_uifullscreen` | Read as each material is finished | Read at each frame and registration, so a material made in the frame the user interface sets it still sees the old value |
| Renderer commands (`imagelist`, `shaderlist`, `skinlist`, `modellist`, `modelist`, `gfxinfo`) | Print OpenGL's state | The same lines from the port's own data. `imagelist` shows lightmaps on unit 1 and everything else on 0, as id placed them, though the port has no units and puts lightmaps in atlas pages. `gfxinfo` gives Metal's vendor, renderer and version with an empty extension list, and reports the paths the port always takes: single indexed draws, multitexture, compiled vertex arrays and the added texture environment on, no compressed textures. 1.32b never adds the `shaderstate` command its shutdown removes; the port has none either |
| The frame (`Com_Frame`, `common.c`) | The server's frame and the client's run on one thread | The server's frame runs on `ServerActor` and the client's on `ClientActor`, one after the other in id's order (D-11): the console variables travel with each server turn and come back with its changes, so each side sees what it would have in id. The parallel work is inside the stages, in the render back end and on the audio actor; `com_parallel` 0 and 1 give the same player state (T13.7) |
| `r_smp` (`tr_init.c`, `tr_backend.c`) | 1 on a Mac with more than one processor: the back end draws frame N on a second thread while the front end builds N+1 | The same pipeline on `RenderActor`. An error in the back end comes out at the next sync, one frame later; the pictures are the same as with `r_smp 0` |
| Video modes (`r_mode`, `GLimp_Init`) | `r_mode` picks a size from a table and `vid_restart` opens a window that size | The window's own size, in pixels, is what the renderer draws at: resizing the window or entering full screen asks for a `vid_restart` at the new size. `r_mode`, `r_customwidth` and `r_customheight` are unused |
| Frame timing (`Sys_Milliseconds`, `IN_Frame`) | The game loop runs as fast as `com_maxfps` allows | A frame runs on each display refresh; while the display link is quiet (the window hidden, the display asleep) a timer runs 20 frames a second so a local server keeps going |
| Mouse (`Sys_ProcessMouseMovedEvent`, `macosx_input.m`) | Deltas from the mouse-moved events; the wheel is a press and a release | Raw moves from `GCMouse`, or the view's own deltas without one, fractions kept for the next move; the wheel is the same press and release. The pointer is captured everywhere but in the console, menus included (`IN_Frame`); id freed it for the console only when windowed, the port always does |
| Keys on the Mac (`macosx_input.m`) | Delete typed a backspace; Command with a key was the key with `K_COMMAND` held; pasting was Shift-Insert or Control-V | Keys go through `MacKeyboard`, Delete still types a backspace, and Command-V also pastes in the console. Losing the window's focus lets every held key go (T13.3) |
| Quitting (`Com_Quit_f`) | Shuts the server and the client down and exits the process | The same shut-down; the app then ends once the host says it stopped |
| Animation file with too few numbers (`UI_ParseAnimationFile`, `q3_ui/ui_players.c`) | `COM_Parse` never returns `NULL`, so the loop over the options before the numbers never ends on a file that holds no number | The native menus stop at the file's end and read the missing numbers as 0, as id does for the numbers it reaches |
| Wrapped text ending in a space (`UI_DrawProportionalString_AutoWrapped`, `q3_ui/ui_atoms.c`) | Reads past the end of its buffer looking for the next space | Stops at the text's end |
| Mouse over a menu whose cursor is -1 (`UI_MouseEvent`, `q3_ui/ui_atoms.c`) | Clears `QMF_HASMOUSEFOCUS` through `items[-1]`, before the item array | Skips the item that isn't there |
| Muzzle flash without a flash model (`UI_DrawPlayer`, `q3_ui/ui_players.c`) | The flash's light is placed at an uninitialised entity's origin | The light is at the scene's origin |
| Films (`cl_cin.c`) | A film is opened and read a chunk at a time from its file as it plays | Read whole from the game's files when it starts, so a slot holds no file; the chunks, frames, samples and times are id's (T13.5) |
| Damaged films (`cl_cin.c`) | Codes that point outside the frames, the codebooks or the chunk read and write whatever memory is there; a picture chunk before the film's size writes through a null pointer | Reads outside give zero and writes outside are dropped; a picture before the size draws nothing. Only damaged films reach them; every retail film and `Reference/roq.py`'s films decode as id's |
| Film chunks (`RoQInterrupt`) | A first chunk larger than the 65,536-byte buffer, or a sound chunk larger than the stack's buffer, overruns it | Capped at the buffer's size, and sound of any size is read whole |
| The `cinematic` command (`CL_PlayCinematic_f`) | Runs the film until its first frame, which never comes if the clock stands still | Gives up after 100,000 runs in which the film's time didn't move |
| 16-bit, half-size and smoothed films (`cl_cin.c`) | Chosen when OpenGL lacks 32-bit textures or a texture of the film's size (the Rage Pro paths) | Not ported: the port's renderers take 32-bit textures of any size, so id never chose them there |
| Elementary actions for a bad client (`be_ea.c`) | `EA_*` index `botinputs[client]` unchecked, and before `EA_Setup` the array is null: a bad number or an early call writes outside it | An action for a number without an input does nothing, and reading one gives an empty input |
| Bot calls with a bad client (`SV_BotGetConsoleMessage`, `SV_BotGetSnapshotEntity`, `BotClientCommand`, `BOTLIB_USER_COMMAND`, `sv_bot.c`, `sv_game.c`) | Index `svs.clients[client]` unchecked | A number that names no slot gets no message, entity -1, or nothing done |
| Debug polygons (`BotImport_DebugPolygonCreate`, `BotImport_DebugPolygonDelete`, `sv_bot.c`) | Kept, up to `bot_maxdebugpolys`, and drawn by the client while `bot_debug` is set; creating one answers its number | Not kept: creating answers 0, as id does when they are full, and deleting does nothing. Only the bot code's debugging draws them |
| The bot library called from inside itself (`botlib_export_t`) | Allowed: a command the library runs for a bot could, through the game, reach the library again | The library is taken out of the server while a call changes it, so a call from inside ends the level with a drop. No path through the retail game is known to do it |
| AAS lump with a negative length (`AAS_LoadAASLump`, `be_aas_file.c`) | Passed to the allocator and the read as a huge size | Read as an empty lump, without a seek |
| AAS file shorter than its header (`AAS_LoadAASFile`) | The rest of the header is whatever was on the stack | Read as zeros, so a short file fails as id's would with a zeroed header |
| AAS file whose records name planes, faces, edges, areas or nodes outside their lumps (`be_aas_sample.c`) | Reads whatever memory is there | Traps on the bad index; the shipped files and `aas.py`'s have none |
| Entity number outside `0..<maxentities` (`AAS_UpdateEntity`, `be_aas_entity.c`) | Indexes `aasworld.entities` unchecked | Answers `BLERR_INVALIDENTITYNUMBER` and changes nothing |
| `max_aaslinks` of 0 or less (`AAS_InitAASLinkHeap`, `be_aas_sample.c`) | Writes the first link's fields outside the heap | An empty heap: every link fails as when it is full |
| Numbers in BSP entity keys (`AAS_VectorForBSPEpairKey`, `AAS_FloatForBSPEpairKey`, `AAS_IntForBSPEpairKey`, `be_aas_bspq3.c`) | `sscanf`, `atof` and `atoi` of the platform: some read hexadecimal, `inf` and `nan` | Decimal only, as the port's other number text |
| The modules' script calls (`PC_AddGlobalDefine`, `PC_LoadSourceHandle`, `PC_ReadTokenHandle`, `PC_SourceFileAndLine`, `PC_FreeSourceHandle`; `cl_ui.c`, `cl_cgame.c`) | Reach the one bot library the server also uses: the client's menus and the server's bots share its 64 source handles and its global defines | The client has a precompiler of its own (`GameClient.precompiler`), with its own handles and defines, because the client and the server run apart (D-11); the server's library keeps its own |
| `__DATE__` and `__TIME__` (`PC_ExpandBuiltinDefine`, `l_precomp.c`) | `ctime` of the local time, then `free` of `ctime`'s static text, which corrupts the heap | Universal time from an injected clock (the Mac's for the client), nothing freed |
| Paths in `#include` and the base folder (`PC_Directive_include`, `PS_SetBaseFolder`, `PATHSEPERATOR_CHAR`) | `\` on Windows, `/` elsewhere | `/`, as id's Mac and Linux builds; the file system takes either |
| Tokens made on the stack (`PC_StringizeTokens` through `PC_ExpandDefine`, `PC_Directive_eval`, `PC_Directive_evalfloat`, `PC_DollarDirective_evalint`, `PC_DollarDirective_evalfloat`, `UnreadSignToken`) | A `#` string's line, subtype and values, `#eval`'s and `#evalfloat`'s values, and the minus sign's line are whatever was on the stack | Zero |
| `defined` at the end of an `#if` line (`PC_EvaluateTokens`) | Reads the next token through a null pointer | "defined without name in #if/#elif" |
| An operator without its values in `#if` (`PC_EvaluateTokens`) | Reads past its list of values | "mising values in #if/#elif", id's own message for the case it caught |
| A number's name in `PC_ExpectTokenType` and `PS_ExpectTokenType` when the subtype has no base (decimal, hex, octal or binary) | Appends to a buffer never set, so the message starts with whatever was on the stack | Starts with the words, such as " float" |
| A punctuation mark's name in `PS_ExpectTokenType` (`l_script.c`) | Passes the table's entry, a structure, to `%s`; on id's x86 builds its first word, the text, printed | Prints that text |
| A library variable ending in a dot (`LibVarStringValue`, `l_libvar.c`) | Adds the terminating zero as a digit, steps past it and reads on beyond the text | Adds the zero as a digit, as id, then stops: `7.` is 2.2 in both |
| `%f` of a value of 2^64 or more in the precompiler's and structure reader's messages and `#evalfloat` | The C library's exact digits | `fixedPointText`, which agrees below 2^64 |
| The box `AAS_PredictClientMovement` tests for `SE_HITBOUNDINGBOX` (`be_aas_move.c`) | Its `mins` and `maxs` are never set, so the box is whatever was on the stack | A box of zero size at the origin; `clientMovementHitBox` gives a box, as `AAS_ClientMovementHitBBox` does. T14.4's predictions leave that event out |
| Lines a prediction draws when asked to (`AAS_ClientMovementPrediction`'s `visualize`) | `AAS_DebugLine` draws each trace and step through the engine's debug lines | Not drawn; the message for a trace that starts in solid is printed as id prints it |
| `AAS_AirControl` (`be_aas_move.c`) | Present but called by nothing, and changes only its own copies | Not ported |
| The routing caches' bound (`AAS_FreeOldestCache`, `be_aas_route.c`) | Read `max_routingcache` but freed the oldest caches only when the zone had less than 1 MB free, which the engine's large zone made rare | The least recently used caches are freed while they hold more than `max_routingcache` kilobytes, sized as id's 32-bit build sized them, and all of them on a map change (audit A14.2); routes are the same (`AASRoutingTests`), only the counts of floods differ |
| A route asked without an origin through portals (`AAS_AreaTravelTimeToGoalArea`, `AAS_AreaReachabilityToGoalArea`) | `AAS_AreaRouteToGoalArea` reads the caller's `reachnum`, never set, as its first answer | Starts from 0; the capture sets it to 0 too |
| `AAS_NearestHideArea`'s tables (`be_aas_route.c`) | A static `hidetraveltimes` sized by the first map, and `areaupdate` indexed by area number in a table sized by reachability areas, so later maps and high area numbers reach past them | Sized for each map's areas; the capture frees and sizes them for each map too |
| `AAS_PointReachabilityAreaIndex` for a point in a cluster portal (`be_aas_sample.c`) | Reads the portal's front cluster number after it has changed the cluster, so the index is of the wrong area | Follows the intent: the portal's area number in its front cluster; the capture swaps the two lines too |
| `AAS_EnableRoutingArea` before the first frame has made the routing | Removes caches from tables that don't exist yet, and crashes | Changes the area's flag and nothing else |
| More than 128 links into an area (`AAS_InitAreaContentsTravelFlags`, `AAS_CreateReversedReachability`) | `startareatraveltimes`, 128 zeros, is read past its end by the flood's first step | Times past the 128th count as 0; no shipped file has such an area |
| Route cache files (`AAS_WriteRouteCache`, `AAS_ReadRouteCache`, `maps/<name>.rcd`) | Read at each map's first frame, written when `saveroutingcache` is set, as raw 32-bit structures | Neither read nor written: the caches are made again as needed (data folders are never written) |
| `forcereachability` and `forceclustering`, or a file without reachabilities or clusters (`AAS_InitReachability`, `be_aas_reach.c`; `AAS_InitClustering`, `be_aas_cluster.c`) | The map compiler's computation runs in the game | The same, frame by frame; the reachabilities, clusters and written file of five retail maps from `pak0.pk3` are id's byte for byte (`retail-reach.tsv`) |
| Reachability frames that take long (`AAS_ContinueInitReachability`) | A frame also stops after 1,000 milliseconds of `Sys_MilliSeconds`, so how many frames the work takes depends on the machine | Stops only when the percentage shown changes, as id's did on a fast machine; the same reachabilities either way |
| `forcewrite`, `aasoptimize`, `grapplereach` and `bot_visualizejumppads` (`AAS_ContinueInit`, `AAS_InitReachability`, `AAS_Reachability_JumpPad`) | Read when they are used, during the frames that make the reachabilities | Read when the map loads, with the other routing variables |
| A negative face number in a bobbing platform's or jump pad's search (`AAS_Reachability_FuncBobbing`, `AAS_Reachability_JumpPad`, `AAS_FaceCenter`, `AAS_PointInsideFace`) | `aasworld.faces[facenum]` with a negative `facenum` reads before the array | The face whose number it is, without the sign |
| The written file (`AAS_WriteAASFile`, `be_aas_file.c`) | `botimport.FS_FOpenFile` with `FS_WRITE`, below `fs_homepath` | `GameFileSystem.save`, through `FileSystemState.prepareToSave`, below the folder for saved files; the data folder is never written |
| Clusters flooded through reachabilities (`AAS_FloodClusterAreas_r`) | Recursive | An explicit stack visiting the areas in the same order, as a map's chain of reachabilities can be thousands of areas long |
| `AAS_AreaVolume` of an area without faces | 0, after reading no faces | 0; the optimised files of the later archives keep no faces, so it is 0 for every retail area |
| An inventory slot outside the inventory (`FuzzyWeight_r`, `FuzzyWeightUndecided_r`, `be_ai_weight.c`) | `inventory[fs->index]` is read unchecked, whatever memory is there | A count of 0; the retail weight files read slots below 256, which the game's inventory has |
| The random fall-back of `GeneticSelection` (`be_ai_gen.c`) | `random()` of exactly 1 makes the start the number of rankings, one past them, and reads what is there | Starts at the first ranking |
| A character file's name of 64 bytes or more (`BotLoadCharacterFromFile`, `BotInterpolateCharacters`, `be_ai_char.c`) | `strcpy` into the 64-byte `filename` overruns it | The whole name is kept and compared |
| An interpolated character (`BotDumpCharacter`, `be_ai_char.c`) | Written to the bot library's log file, when one is open | Not written: the port keeps no log |
| `Characteristic_String` with a size of 0 (`be_ai_char.c`, `BOTLIB_AI_CHARACTERISTIC_STRING`) | `strncpy` of `size - 1` bytes, a huge count, overruns the buffer | Nothing is written |
| Weight configurations handed to the game modules (`ReadWeightConfig`, `be_ai_weight.c`) | Pointers, the cached ones shared by every state that read the same file | Handles into the library's store (`WeightConfigurationHandle`), shared the same way, so evolving or interbreeding one changes it for all |
| `missing }` at the end of a synonym file (`BotLoadSynonyms`, `be_ai_chat.c`) | `SourceError` is called after `FreeSource`, on freed memory (the capture program crashes there) | Reported with the file's name and last line, and the synonyms are left out |
| Loading a chat file into a state whose chat is kept for other bots (`BotLoadChatFile`, `BotFreeChatFile`) | The kept chat is freed while the cache still holds it; a later bot that loads it, and the shutdown, use freed memory | Only a chat no cache holds is freed |
| `BotInitialChat` and `BotNumInitialChats` on a state that has no chat (a failed load, as retail `bots/cadaver_t.c` gives) | Read the chat's kinds through a null pointer | No line is built, and the count is 0 |
| A chat kind's name of 32 bytes or more (`BotLoadInitialChat`) | `strncpy` leaves `name` without an end, so a search runs into the next field | The first 32 bytes are kept |
| A line's variable `\x01v8\x01`, or one whose digits make a negative number (`BotExpandChatMessage`) | `match->variables[num]` is read outside the eight | Gives no text |
| Variables of `BotInitialChat`/`BotReplyChat` that together reach 256 bytes | `strcat` into the 256-byte `match.string` overruns it | The text stops at 255 bytes |
| A console message or a matched message of 256 bytes or more (`BotQueueConsoleMessage`, `BotFindMatch`) | `strncpy` of 256 bytes leaves the text without an end | The first 256 bytes are kept; the bytecode's `bot_consolemessage_t` gets 255 and a zero |
| `max_messages` below 1 (`InitConsoleMessageHeap`) | Links written outside the empty heap | No console message can be queued |
| A bot's session string naming a goal state, an unknown long-term goal or a node the port doesn't have (`BotReadSessionData`, `ai_main.c`) | `sscanf` writes the numbers into the state as they are | An unknown long-term goal is read as none; every other field as id |
| The `roaming` part of a bot's info string when its goal stack is empty (`BotSetInfoConfigString`, `ai_main.c`) | `trap_BotGetTopGoal` fails and the goal is whatever was on the stack, so the name is too | A zeroed goal, so the name is that of goal number 0 |
| Waypoints (`BotCreateWayPoint`, `BotFreeWaypoints`, `ai_main.c`) | A static array of 128 linked through pointers | ``BotWaypointPool`` counts the free ones out of 128; a bot's own list is an array |
| Uninitialised locals of the movement AI (`BotMoveToGoal`'s `bot_moveresult_t` fields that `BotClearMoveResult` leaves, the view angles `BotTravel_BFGJump` reads before it sets them, the origin `BotFuncBobStartEnd` leaves when no mover has the model; `be_ai_move.c`) | Whatever was on the stack | Zero. The bots' reference build (`idcapture-bots`) is compiled with `-ftrivial-auto-var-init=zero` so id's code gives the same |
| `BotGetWeaponInfo` for the weapon number one past the configuration's last (`be_ai_weap.c`) | `weapon > wc->numweapons` lets it through and copies the entry after the array | Nothing is written, as for a number out of range |
| A projectile's `model` key (`projectileinfo_fields`, `be_ai_weap.c`) | The field uses the weapon's offset of `model` (88), so its text lands 8 bytes into the projectile's `model` and runs into `flags` and `gravity` | The model stays empty and bytes 72 to 79 of the text become `flags` and `gravity`, as in id; bytes 0 to 71, which id leaves in the rest of `model`, are not kept. No retail projectile has the key |
| The movement AI's model types (`modeltypes`, `be_ai_move.c`) | `MAX_MODELS` (256) entries, indexed by a model number that may be 256 | 257 entries, so model 256 is a type like the others |
| `trap_BotReachabilityArea`'s second argument (`g_syscalls.c`) | Named `testground`, passed to `BotReachabilityArea` as the client the trace passes through; id's game never calls it | The native game's trap takes it as a client |
| `trap_AAS_AreaInfo` for an area the map doesn't have (`BotTestAAS`, `ai_main.c`) | Returns 0 and leaves the caller's structure as it was, which `BotTestAAS` prints anyway | The native game's trap gives no information and the cluster printed is 0 |
| A player's score in the bots' rankings when the slot has a named configuration string but no client (`BotIsFirstInRankings`, `BotIsLastInRankings`, `BotFirstClientInRankings`, `BotLastClientInRankings`, `ai_chat.c`) | `BotAI_GetClientState` fails and leaves the local `playerState_t` as it was: the previous player's, or uninitialised stack for the first | The previous player's score, 0 for the first |
| The weapon `BotChat_HitNoKill` names when the bot's enemy isn't a client (`ai_chat.c`) | Reads `g_entities[bs->enemy].client->lasthurt_mod` unchecked | `[unknown weapon]` |
| `EntityIsDead` for a client number whose client isn't in use (`ai_dmq3.c`) | `BotAI_GetClientState` fails and the uninitialised local `playerState_t`'s `pm_type` decides | Not dead. Every caller first checks that the library's entity is valid, which a client not in use isn't |
| Goals the deathmatch AI builds on the stack (`BotAttackMove`'s chase goal, `BotAimAtEnemy`'s corner goal, `BotGetAlternateRouteGoal`, `BotGoalForBSPEntity`, `ai_dmq3.c`) | Only the fields named are set; the rest is whatever was on the stack | The rest is zero |
| A bot's activate goal stack (`BotPushOntoActivateGoalStack`, `BotPopFromActivateGoalStack`, `ai_dmq3.c`) | A heap of 8 goals linked through pointers, the top in `bs->activatestack` | 8 slots linked by index (``BotState/activateGoalSlots``, ``BotState/activateStack``); the same slot is chosen and the same goals stay seen for two seconds after they are let go |
| `trap_BotReplyChat`'s variables 0 to 5 in `BotCheckConsoleMessages` (`ai_dmq3.c`) | `NULL`, which the library skips | Empty texts, as the native game's trap takes texts only |
| A patrol order that fails part-way (`BotGetPatrolWaypoints`, `ai_cmd.c`) | Sets `bs->patrolpoints` to `NULL` without freeing it and leaves `bs->curpatrolpoint` in the old list, so a patrolling bot walks the old route to its end | The old points are forgotten without going back to the pool, as in id, and the bot's current patrol point with them, so it stops patrolling at once |
| A checkpoint when all 128 waypoints are taken (`BotMatch_CheckPoint`, `ai_cmd.c`) | `BotCreateWayPoint` returns `NULL` and the order writes through it | The checkpoint isn't made; the bot's other checkpoints stay |
| The bot a capture the flag leader orders when its team shrank since it last counted (`BotCTFOrders_*`, `ai_team.c`) | Reads past the sorted team mates into an uninitialised array on the stack | Client 0 |
| The name a bot asks about when it can't find a team mate it was told to help (`BotMatch_HelpAccompany`, `ai_cmd.c`) | `ClientFromName` of an unset buffer for a team chat, whose target is ignored | The bot's own number, also ignored |
| A bot's log of node switches past 51 lines in one frame (`BotRecordNodeSwitch`, `ai_dmnet.c`) | Writes past `nodeswitch[MAX_NODESWITCHES+1]` | Keeps every line in an array; `BotDumpNodeSwitches` prints them all, as id does when nothing was overwritten |
| A bot with no node when its node runs (`bs->ainode(bs)`, `ai_dmq3.c`) | Calls a null pointer; `BotDeathmatchAI` enters a node first, so it doesn't happen | ``NativeGame/runNode(of:)`` does nothing and finishes the frame |
| The chase goal and the item goals of an empty stack in the node machine (`AINode_Battle_Chase`, `AINode_Battle_NBG`, `AINode_Seek_NBG`, `BotGetItemLongTermGoal`, `ai_dmnet.c`) | Only the fields named are set, or the goal is whatever was on the stack; an empty stack times the node out first, except at a level time of exactly 0 | The rest is zero, and a long-term goal read from an empty stack is none |
| A trace that passes entity -1, which the bot library sends when it drops a floating item to the floor (`SV_ClipMoveToEntities`, `sv_world.c`; `BotInitLevelItems`, `be_ai_goal.c`) | `SV_GentityNum(-1)` points before `g_entities` and the owner is read from the module's memory there (0 in the retail `qagame.qvm`) | A bytecode module reads the same word (``ServerWorld/owner(ofPassed:among:in:)``); the native module keeps nothing before its entities, so there is no owner. At map load no linked entity has owner 0, so the two agree |
| The modules a game runs (`VM_Init`, `vm.c`) | `vm_game`, `vm_cgame` and `vm_ui` start at 2, the compiled bytecode | They start at 0, the native Swift modules (owner's call, 17 December 2026). In a mod (`fs_game` set) they run the mod's bytecode, translated to Swift where `Scripts/translate-qvms.sh` translated it, until a native port exists (*Team Arena*'s comes with Phase 17). `MachineCommandTests` |
| A local game's `sv_pure` (`SV_Init`, `sv_init.c`) | Starts at 1, so a local game forces the bytecode cgame and ui (`cl_cgame.c`, `cl_ui.c`) | The app's host starts it at 0 (owner's call, 17 December 2026), so its games run the native modules; a player who sets it to 1, and a server that is pure, still get the bytecode. The server alone keeps id's 1, which its captures pin |
| The frame rate (`Com_Frame`, `common.c`; `GLimp_EndFrame`) | `com_maxfps` starts at 85; frames wait for the display's refresh when the driver's swap interval does | `com_maxfps` starts at 0 (owner's call, 17 December 2026). With `r_swapInterval` 0, id's default, the app's layer doesn't wait for the display (`displaySyncEnabled` off) and the host runs frames as fast as the millisecond clock lets it; with `r_swapInterval` 1 it runs one on each refresh. `GameHost.run()` |
| The modules' 640 × 480 screen on a wide display (`CG_AdjustFrom640`, `cg_drawtools.c`; `CG_CalcFov`, `cg_view.c`) | Pictures stretch sideways to the screen's width; the player's view keeps `cg_fov` as its horizontal field of view, so a wide screen sees less above and below | Design decision D-9: on a screen wider than 4:3 the client places the cgame's and the user interface's pictures and model views in the centred 4:3 rectangle, and widens the player's view so its vertical field of view is 4:3's; the gun looks as at 4:3. The modules don't know. `VirtualScreenPlacement` |
| Texture quality and antialiasing (`R_Register`, `tr_init.c`; `GL_TextureMode`, `tr_image.c`) | `r_picmip` starts at 1 (textures halved) and `r_textureMode` at `GL_LINEAR_MIPMAP_NEAREST`; there is no anisotropic filtering or multisampling | Owner's call, 17 December 2026: the app's host starts `r_picmip` at 0, `r_textureMode` at `GL_LINEAR_MIPMAP_LINEAR`, and adds ioquake3's `r_ext_texture_filter_anisotropic` (1), `r_ext_max_anisotropy` (16, mipmapped textures only) and `r_ext_multisample` (4, lowered to what the GPU draws with). All are latched: `vid_restart` applies them. The renderer itself keeps id's defaults (the new three off), which the id comparisons pin. With samples, the samples and depth live in tile memory only: each pass first copies the latest frame into its samples (`FrameSeed`), so edges carried over from the last frame lose their antialiasing until drawn again, and resolves into the other of two one-sample frames, which the screen pass and screenshots read; flares' tests count any sample. `GameHost.qualityVariables`, `RenderTargets`, `FrameSeed`, `QualitySettingsTests`, `QualityWorldTests` |

## Harness-only changes

### The id capture program

| Change to the copies | Why |
| --- | --- |
| `long` becomes `int` in `md4.c` and `q_math.c` | It had 32 bits on every machine id shipped for, and has 64 on arm64 |
| `CL_AddKeyUpCommands` receives the event's time | Otherwise the trace holds an address that changes with every run |
| The server captures write the folder they run in as `<work>` | With `developer` on, id prints `fs_basepath`'s default, the working folder, which is a new temporary folder in each run |
| `anykeydown` is a signed `int` | id clamps it at zero, which needs a sign; clang makes a `qboolean` unsigned |
| `paksort` gets the size of a pointer, not 4 | Pointers have 64 bits on arm64 |
| `FS_SetRestrictions` returns at once | It wants the retail `productid.txt`, and the scripts make their own archives |
| `long` becomes `int` in `cm_trace.c` | As for `q_math.c`: its `SquareRootFloat` reads a float's bits |
| `CM_ClipHandleToModel` takes the temporary capsule's handle | id refuses its own handle, so no trace against a capsule could be captured |
| `CM_EdgePlaneNum` gives no plane for a cell without one | id reads in front of its list, and what is there depends on the build |
| The collision files use the program's own `Hunk_Alloc`, and are built with `NDEBUG` | id's hunk keeps addresses in an `int`. Its release builds had no assertions, and one fails for a capsule that grazes a sphere |
| Traces print a plane without a normal as plain zeros | The signs of the zeros mean nothing, and the port has no plane there |
| `world.c` only marks a point in a temporary capsule | 1.32b stops the game there; the copy that takes the handle tests the planes of the last box made |
| `VM_Call` gathers its arguments into an array before calling the interpreter (`vm.c`) | id passes them on as variable arguments read as an array, which only some ABIs allow; arm64 isn't one |
| `server.c` stands in for the client, the bot library and the network, and its clock stands still at 0 | They come in later phases; without them the server's own code runs unchanged. Bots are off (`bot_enable 0`) until Phase 14 |
| The port's spawn test compares only the lines the game prints | The engine's own lines list the hunk and the files, which differ between the two programs |
| `vm_interpreted.c` starts with a zeroed operand stack | What a `PUSH` uncovers is otherwise left from other code |
| `vm_interpreted.c` has `BCOM` as `vm_x86.c` does, and `CVFI` as x86 does | See above; arm64 gives other numbers for `CVFI` |
| `Huff_Compress` and `Huff_Decompress` start with a zeroed buffer | Their last byte can otherwise be what was on the stack |
| `SV_SendClientSnapshot` (`sv_snapshot.c`) starts with a zeroed buffer | A snapshot that ends on a whole byte carries one byte more that nothing wrote, which id fills from its stack; the port and the copy send zero, scrambled. The client never reads it |
| The capture sets `net_qport` before each channel | id reads it once for a process, and the capture runs many clients |
| `server_clients.c` plays the players with id's client channel code (`cl_net_chan.c`), which registers `sv_pure` a second time | The capture's own warning; the port's client test compares that step without its printed lines |
| `client_director.c` compiles `snd_dma.c` behind the client capture's recording sound system, with the Mac's DMA (`macosx_snddma.m`: 65,536 samples, chunks of 8,192) played at the client's time, `Com_Milliseconds` the client's time, painting that only moves the painted time, no music stream, and `s_channels` and `loop_channels` held in one structure in declaration order | T12.2 needs id's channel decisions for the calls a demo makes; where the two arrays land in memory is up to the compiler, so the copy fixes them in declaration order, the order the port reads them in |
| The client capture's `snd_mem.c` reads the client's time as `Com_Milliseconds` | `S_LoadSound` stamps each sound with the clock, which without a started client is not there |
| The players' messages start from a zeroed buffer | A message that ends on a whole byte carries one byte more that nothing wrote; id's client sends what its stack held there. The server never reads it |
| `rand` is `Q_rand` from 1999 in the server program, and `Com_Milliseconds` is 0 | The level's checksum feed, which keys the moves, is then known |
| The bot library answers only whether a map for bots is loaded, with no | The game asks as a player joins, even with bots off. The port answers the same until Phase 14 |
| The summary leaves out the lines `Cvar_Set2` prints for developers | The port sets variables in silence on purpose (above) |
| `serverinit` registers `cl_paused` and `sv_paused`, and `NET_Sleep` returns at once | `SV_Frame` reads the first two, which `Com_Init` registers, and a dedicated server waits in the third for its next frame, which the script's next step is |
| The commands scenario's player asks for no delta after a level change until a snapshot comes | id's client does the same (`CL_WritePacket`, `cl_input.c`); asked for one, id deltas from its new, zeroed entity store and the port from the old frame's own entities (above) |
| The test of `retail-commands.txt` skips id's "Can't find maps/nosuchmap.bsp" line | `FS_FOpenFileRead` (`files.c`) prints it for developers; the port's file system reports a missing file by returning nothing, and `SV_Map_f`'s own line follows in both |
| `WriteClients` writes no clients or configstrings after `killserver` | `SV_Shutdown` frees them; the port's test writes none either |
| `sv_client.c` is built without `NDEBUG`, but the scripts never send an illegible message | Its drops for one are only in debug builds |
| `bg_public.h` can be included twice | The capture's file for connections needs the client's and the server's headers |
| `assets_textures.c` stands in for OpenGL: `qglTexImage2D` and `qglTexParameter*` write what they are given, and there is no second texture unit | `tr_image.c`'s output is what it gives OpenGL (T9.2) |
| `assets_shaders.c` makes 2 × 2 black lightmaps, an empty back end, and a `CIN_PlayCinematic` that returns 0; `RE_RegisterShaderNoMip` and `R_FindShader` are reached under other names where `assets_materials.c` includes `tr_shader.c` | `tr_shader.c`'s output is the shaders it finishes (T9.3); lightmaps' texels and films are later phases' |
| `assets_stages.c` includes `tr_noise.c`, `tr_shade_calc.c` and `tr_shade.c`, with `rand` and `srand` as the Windows C library's, clears `tess.svars` before each stage, and sets the entity, viewer and `tr.identityLight` itself | The stage maths' output is each vertex's colour and coordinates (T9.4); id would keep what the last stage left, and the world, the view and overbright light are later phases' |
| `tr_main.c`'s `SWAP_DRAW_SURF` swaps whole `drawSurf_t`s, and its size check expects two pointers | A `drawSurf_t` is a sort key and a pointer: 8 bytes on id's machines and 16 on arm64, where the macro's two `int`s swap only half of each |
| `assets_world.c` sets `max_polys` and `max_polyverts` to `tr_init.c`'s minimums and gives the scene's polygons fixed arrays | `R_Init` sets them from `r_maxpolys` and `r_maxpolyverts`, whose defaults are those minimums |
| `assets_view.c` writes the sorted list where `R_AddDrawSurfCmd` would queue it, and `assets_world.c` replaces `GLimp_LogComment` and the clock | The trace is the list; there is no back end |
| The retail material capture restarts the shader list every 400 names | Keeps it under `MAX_SHADERS` and the images under `MAX_DRAWIMAGES`, as a level does |
| Folders are read in name order | Otherwise listings depend on the disk |
| `idcapture-movement` builds the game's `bg_pmove.c`, `bg_slidemove.c`, `bg_misc.c` and `q_math.c` as `qvmfloat.py` stages them: every float literal single, the constant expressions lcc folds written as the float they make, `sin`, `cos`, `atan2` and `sqrt` taken in double and rounded back as the engine's system calls do | The retail game is bytecode, whose arithmetic is all single precision; compiled natively, clang would keep `double` and give other bits |
| The movement capture traces against the world alone, the entity being the world on a hit and none otherwise; contents are the world's | Entities come with the game's world (7.7b on); `SV_Trace` gives the same before it looks at them |
| The movement capture's `trap_SnapVector` rounds to nearest-even (`rintf`) | `Sys_SnapVector` does on id's x86 builds. The bytecode's own `SnapVector` truncates, and the port has both |
| The movement capture starts players at a spawn point it chooses by number, 9 units up, or at a place it is given | `SelectSpawnPoint` (`g_client.c`) is in the game module and draws from `rand` |
| Built as little-endian Linux without assembly, with signed `char` | The nearest of id's own platforms. `M_PI` is a `double` there, as in id's Mac build |
| `idcapture-movement` also builds the game's `bg_lib.c` as `qvmfloat.py` stages it, its functions renamed `Lib_*` | The bytecode's own C library (`rand`, `atoi`, `atof`, `sscanf`, `vsprintf`), which differs from the system's; `movement-library.txt` checks the port's against it |
| `assets_roq.c` includes `cl_cin.c` and stands in for the renderer, the sound system and the clock: they write what they are given, and the clock moves on a set step each time it is read | T13.5 compares the port's client with id's film code; the clock makes the times repeat |
| `cl_cin.c`'s motion codes cast `cin.mcomp`'s entries to `int` | They are `long`, which has 64 bits on arm64, and id's offsets wrap as 32-bit numbers |
| The capture sets `glConfig.maxTextureSize` to 2,048 and registers `r_inGameVideo`, `timescale` and `nextmap` as `CL_Init` and `Com_Init` do | Otherwise id takes the Rage Pro's half-size path (above), and reads a null cvar |
| The film capture ends each `film` step with `RoQShutdown` and frees the slot's name | As `CIN_RunCinematic` ends a film, so the next step starts from a free slot |
| `idcapture-server-bots` builds `server.c` without its stand-ins for the bot library, links the real `sv_bot.c` and every `botlib/*.c`, makes the library's `rand` the Windows C library's from seed 1, has `Sys_CheckCD` say yes, gives `sv_bot.c` the program's own `Hunk_Alloc`, and passes each command a bot sends through `Sq3_BotExecute`, which writes it and runs `SV_ExecuteClientCommand` | The match of bots (T14.6) needs id's own server side of the bot library. The library's random numbers are then those of id's Windows build, as everywhere in the bot captures; there is no compact disc to look for; id's hunk keeps addresses in an `int`; and the trace records the bots' commands where they happen |
| `be_aas_route.c`'s `reachnum` starts at 0 in `AAS_AreaTravelTimeToGoalArea` and `AAS_AreaReachabilityToGoalArea`, `areaupdate` is sized for the larger of the reachability areas and the areas, and `hidetraveltimes` is made again for each map; `be_aas_sample.c`'s portal lines in `AAS_PointReachabilityAreaIndex` are swapped | id's undefined reads (above); the port does the same on purpose |
| `bots_routing.c` writes `(TFL_DEFAULT) & ~TFL_JUMPPAD` | `be_aas.h`'s `TFL_DEFAULT` has no parentheses, so `TFL_DEFAULT & ~TFL_JUMPPAD` masks only its last flag |
| `matchframes` runs the command buffer, then `SV_Frame`, with no client frame between | A dedicated server's `Com_Frame` does the same (`common.c`); the game's own clock seed is the capture program's still clock, so it is the same in every run |
| `Reference/botlayouts.py` compiles id's headers for i386 to assembly and reads `offsetof` back | The bytecode's structures have 32-bit x86's layout; nothing is run, so the 64-bit Mac can make it (`bot-layouts.txt`) |
| `long` becomes `int` in `l_script.c`, `l_precomp.c` and `l_struct.c`, `long double` becomes `double` in `l_script.h`, and a double that becomes an `unsigned long` goes through `Sq3_WindowsUnsignedLong` | id's Windows build had a 32-bit `long`, an 8-byte `long double`, and `_ftol`, which keeps the low 32 bits of a 64-bit truncation and gives 0 out of range; arm64 saturates. The port's `WindowsConversion` does the same |
| `l_precomp.c`'s `time` and `ctime` read `Sq3_BotClock` in universal time, set by `botclock`, and its `free` of `ctime`'s text does nothing | Repeatable `__DATE__` and `__TIME__`; the `free` crashes here |
| Tokens that `l_precomp.c` made on the stack start from zeros (`memset` in `UnreadSignToken`, `PC_ExpandDefine`, `PC_Directive_eval`, `PC_Directive_evalfloat`) | Their unset values were whatever was on the stack (above) |
| `bots-precompiler.script` never ends an `#if` line with `defined`, and no capture asks `PS_ExpectTokenType` for a punctuation mark or a number's name without a base | id's code crashes or prints memory there (above) |
| `bots_weights.c`'s verbs on an empty weight slot do nothing, but `weights` and `weightdump` | id's functions read through the null configuration a failed `ReadWeightConfig` gives; `fw_items.c`, `fw_weap.c` and `cadaver_i.c` fail alone |
| `bots_chat.c`'s `chatinitial` and `chatnum` on a state without a chat write `nochat` and call nothing; `bots_chat.py`'s made-up files avoid the other faults of `be_ai_chat.c` above (an unclosed synonym file, reloading a kept chat, long kind names, variables of 256 bytes) | id's code reads through null or freed pointers there |
| `bots.c` asks `bots_chat.c` before `bots_weights.c` | `bots_weights.c` takes any verb it doesn't know when its slot 0 is empty |
| `bots_goals.c`'s `weaponinfo` asks for weapons 0 to 31, not 32 | `BotGetWeaponInfo` copies the entry past the end of the weapons for 32 (above), memory the port doesn't have |

### ioquake3

These are ours, made by `patches/` and the build options, and are not differences between the two engines.

| Change | Why |
| --- | --- |
| arm64 only, `-ffp-contract=off`, no link-time optimisation | The port's one architecture; no fused multiply-add anywhere in the binary (risk R1), which `build.py` checks |
| `renderergl1` linked into the client, `renderergl2` not built | The classic renderer is the one that descends from 1.32b's |
| No game libraries, no QVM compiler | The reference runs the retail `qagame`, `cgame` and `ui` bytecode from `pak8.pk3`, as the port does |
| OpenAL, HTTP download, Ogg codecs, VoIP and Mumble off | Not in 1.32b |
| A second client in `build/openal` with OpenAL on, loaded from the Mac's framework at run time | T12.9's reference for spatial sound (D-12); the other captures keep the build without it |
| `sq3_openal` writes every sound call, and after each update the listener and every source as OpenAL holds them (`patches/03-openal-capture.patch`, `capture/sq3_openal.c`) | T12.9 compares them with the port's placement; `audio.py` runs it on `four.dm_68` as a timedemo |
| Client links the installed SDL2, not ioquake3's bundled binary | macOS refuses to load the bundled, unsigned library |
| Version string `1.36_sq3-reference` | A patched build must not pass for stock ioquake3 |
| Injected clock, injected seed, `sq3_*` commands | Repeatable captures |
| With an injected seed the client starts neither renderer nor sound | `sq3_network` needs the client's code, not its window |
| `sq3_realtime` writes `cls.realtime` | T9.6 draws the main menu at the time the reference's screenshot was drawn (`screen.py`) |
| `sq3_view` draws one view of the world with `RE_RenderScene` and takes a screenshot of it | T10.5 compares the port's views of q3dm1 with ioquake3's; `screen.py` runs the views from a config file because the client keeps only 32 `+` commands, and sets `r_fastsky 1`, `sv_pure 0` and `bot_enable 0` |

## To check when its phase arrives

- File-system behaviour ioquake3 changed for security: QVM and config loading rules, `fs_homepath` layout, pure-server checks (Phase 15; Phase 2 used only id's code).
- Snapshot limits ioquake3 raised or bounds it added (Phases 7 and 8).
- `renderergl1` changes since 1.32b that alter draw order or shader parsing (Phases 9 to 11).
