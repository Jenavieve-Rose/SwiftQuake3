<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 14 audit: Bots and single player

Run on 17 December 2026 against the working tree that becomes the commit `Phase 14: Bots and single
player`, on `main` after `Phase 13: Playable game` (`9db9380`). Checklist: design doc 7.4 (S1–S10) and Phase 14's
own items (A14.1–A14.3).

Tools: macOS 27.3, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

`Scripts/verify.sh`: every step up to Thread Sanitizer passed: lint, imports, test targets, the project, translation, Debug and Release builds of the package and the app from nothing with no warnings, `q3tool`, T5.9, and every package test under Metal validation (627 tests, all passing; 8 skipped: three wait for Phase 15, ledger L-2 and L-3, and five run only optimised). The first run had failed T12.9 once (F-20). The owner stopped the Thread Sanitizer step on 17 December 2026 because the whole suite took hours, and made a gate verify its own phase: `verify.sh` now runs the tests in the files changed since the last phase commit, optimised and under Thread Sanitizer, and `--all` runs everything. The owner then closed the gate before that run finished, so Phase 14's tests under Thread Sanitizer wait for Phase 15's gate (ledger L-7)

`Scripts/parity.sh`: passed. It rebuilt id's C references and the ioquake3 reference, and all 78 pinned captures reproduce byte for byte, the 15 new bot captures and `retail-bot-match.txt` among them. It now also checks T14.7's `bot-library-calls.tsv` and `bot-layouts.txt` against id's headers (`Reference/botcalls.py`, `Reference/botlayouts.py`), which match

Phase 14 adds 304 Swift files, 47,952 lines, and changes 37 more (one more is deleted: the module's placeholder
`Quake3BotLibrary.swift`), plus 22 fixtures (2.1 MB), 12 id capture files (`Reference/id/bots*.c`,
`server_bots.c`) and 11 Python scripts that build them:

- `Quake3BotLibrary` is new (135 files, 22,863 lines): id's `botlib` as one `BotLibrary` value that reaches the
  world only through `BotLibraryImport` (`botlib_import_t`): the script reader and precompiler (`Script/`), AAS
  files, queries, reachability, clustering, routing and movement prediction (`Navigation/`), elementary actions
  (`Actions/`), characters, chat, goals, weights, weapons and movement AI (`AI/`).
- `Quake3Server/Bots` is the bridge (28 files, 4,158 lines): `BotLibraryCall` is the exhaustive enum of the
  library's `GameImport` calls, `ServerBots` owns the library, and the bytecode's structure layouts are read
  and written through `VMMemory` (`BotStructureBytes`). `Quake3Server/World` gains the traces and entity queries
  the library asks for.
- `Quake3Game/Bots` is the native bot AI (88 files, 14,845 lines: id's `ai_main.c`, `ai_dmq3.c`, `ai_dmnet.c`,
  `ai_chat.c`, `ai_cmd.c`, `ai_team.c`, `ai_vcmd.c` and the rest of `g_bot.c`), reached through
  `GameBotServices`; `Quake3Game/Module` gains the hooks it needs.
- `Quake3Client` makes the modules' precompiler calls (`PC_*` for `cgame` and `ui`). `Quake3Host` starts a game
  with bots (single player: `spmap`, tiers, awards, `bot_minplayers`). `Quake3Foundation` gains `WindowsRandom`,
  the Windows C library's `rand` that the library and `Noise` use (`WaveTables`).
- 49 new test files (5,851 lines) and the fixtures they replay.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | Debug and Release builds of the package and the app from nothing in `verify.sh`, with no warnings |
| S2 | Pass | `swift format lint --strict --recursive Engine/Package.swift Engine/Sources Engine/Tests App AppTests` and the two translated files, as `verify.sh`'s lint step runs it: no output, exit 0 |
| S3 | Pass | In the 341 new or changed Swift files: no force unwrap, `try!`, `as!`, `fatalError(`, `@unchecked Sendable`, `unsafe` or `nonisolated(unsafe)`. The only `preconditionFailure` is `WeightConfigurations.swift:49` (a freed weight handle used: a programming error, the handle is the port's own). `SinglePlayerTests` mentions `host.fatalError`, a property. `weak var client` in `ClientGameBridge.swift:22` was there at Phase 13 and is not changed |
| S4 | Pass | Review against 5.3: `BotLibraryHandle<Kind>` (`BotCharacterHandle`, `BotMoveStateHandle`, `BotGoalStateHandle`, `BotChatStateHandle`, `BotWeaponStateHandle`), `ChatStateHandle`, `WeightConfigurationHandle`, `BotNode` (id's `ai_node` function pointers), `TeamMessage`, `BotPrintKind`, `BotLibraryCall`, `BotLibraryStatus` (`BLERR_*`) replace id's integers and function pointers; travel and route flags are `AASRouteFlags`. Integers stay where the bytecode passes them: `BotLibraryCall` is built from the syscall number and the library's `freeCharacter(_:world:)`, `freeMoveState(_:world:)` and `freeGoalState(_:world:)` take the bytecode's `Int32`; the native module's typed `BotLibraryHandle`s convert at the trap |
| S5 | Pass | Review. Calls read as `library.loadMap(_:mapChecksum:maximumLinks:files:engine:)`, `library.freeChatState(_:world:)`, `services.withBotLibrary(in: &self) { library, world in … }`, `BotLibraryCall(number: 403)` and `precompiler.loadSource(…)`. Library names follow id's with Swift's spelling (`setUpBotLibrary`, `shutDownBotLibrary`) |
| S6 | Pass | Every new or changed Swift file of the phase is 300 lines or less (`wc -l` over 341 files: none over) |
| S7 | Pass | AAS files: identifier, version (4 and 5, version 5's header unscrambled), the map checksum and every lump's offset and length are checked, and a negative length reads as empty (`AASWorld+Loading.swift`); records that name planes, faces, edges, areas or nodes outside their lumps trap (rows in `DIFFERENCES.md`). Script reader: tokens of `MAX_TOKEN` or more are an error, as id's (`ScriptLexer+Reading.swift`), and the precompiler's `#if`, `defined` and include cases that read a null pointer or past a list give id's messages. Bridge: structures from bytecode memory go through `VMMemory` (`BotStructureBytes`) and a bad client number answers `BLERR_INVALIDCLIENTNUMBER`. `DIFFERENCES.md` gains 87 rows this phase, almost all id's out-of-bounds reads, uninitialised stack and overruns (bad bot clients, entity numbers, `max_aaslinks`, character, chat and weight limits, the waypoint array) |
| S8 | Pass | Every chunk has its test; see the table below. `Scripts/check-test-targets.sh`: "every module with code has tests, and the scheme runs every test target." |
| S9 | Pass, after F-13 | New Swift, C, Python and script files start with the SPDX line (`AASReplay+Routes.swift` had it after its imports: F-13). Fixtures hold no retail data: the `bots-*.txt` ones are synthetic (the room map, hand-written weight, chat and script files), the `retail-*` ones are call rows with sizes and CRCs (`retail-bot-match.txt`, 173 KB: 2,000 frame rows, 821 entity rows of positions, 603 client rows, configstrings and bot commands; `retail-bot-chat.tsv`, 456 KB: counts and CRCs of replies), the largest 456 KB; `bot-layouts.txt` is structure offsets. No `.pk3`, `.bsp`, `.aas` or `.qvm` among the new files, and `Game3/` stays in `.gitignore` |
| S10 | Pass | `Scripts/check-imports.sh`: "every import is an Apple framework or a SwiftQuake3 module." No "ioq3" or "ioquake" in any new or changed Swift file, nor in the new `Reference/id`, `Reference/*.py` or `Scripts` files; behaviour comments cite id's files (`be_aas_route.c`, `ai_dmnet.c`, …) |

## Phase 14 items

| Id | Result | Evidence |
| --- | --- | --- |
| A14.1 | Pass | `Quake3BotLibrary` has no `static var`, no global `var`, no `nonisolated(unsafe)` and no class: `BotLibrary` is a `Sendable` struct (`Interface/BotLibrary.swift:27`) holding the AAS world, the weights, characters, chat, goal, movement and weapon states, and the library variables. The server owns the one value, `ServerBots.library` (`Quake3Server/Bots/ServerBots.swift:20`, held by `GameBridge.bots`). The native game reaches it only through `GameBotServices.withBotLibrary(in:_:)`, which the bridge implements (`GameBridge+BotServices.swift:126`) and which lends the library and the world to a closure. The 658 `static let`s are constants |
| A14.2 | Pass | Caches are bounded by `max_routingcache` (default 4096 KB): `AASWorld+RoutingCache.swift` frees the oldest while `cacheBytes` is over it, which id's code read but only applied when the zone was short (`DIFFERENCES.md`). `loadMap` calls `freeRouting()` (`AASWorld.swift:135`), which replaces the whole `AASRouting` value, so no cache of one map reaches the next; it goes with the library on `shutdown`. `AASRoutingTests.boundedCachesRouteAlike` replays `q3dm1`'s routes with the bound at 1 GB and at 128 KB and gets the same routes, with fewer caches held at 128 KB |
| A14.3 | Pass | No `unowned` anywhere; the one `weak` (`ClientGameBridge.client`) is from Phase 13. `Quake3BotLibrary`, `Quake3Game/Bots` and `Quake3Server/Bots` declare no class. id's pointer graphs are arrays and indices: routing caches are `AASRouting.caches` (an array of optional caches) with `freeCaches` and per-cluster and per-portal index tables; reachabilities are `(first, count)` ranges of one array; the goal state's level items and avoid tables and the movement state's avoid tables are arrays; the weight handle is a `position` in the library's store, and `BotWaypointPool` replaces `ai_main.c`'s 128 linked waypoints. Reviewed by sampling these types, not by reading every list of the chat code. Configurations are handed to the game modules as handles, not pointers (`DIFFERENCES.md`) |

## Chunks and tests

| Id | Result | Evidence |
| --- | --- | --- |
| 14.1, T14.1 | Pass | `ScriptTraceTests` (2): token streams of the precompiler, scripts and structure readers equal id's `l_*.c` on `bots-script`, `bots-precompiler`, `bots-structures` and `retail-bot-scripts.tsv` |
| 14.2, T14.2 | Pass | `AASWorldTests` (2): a synthetic file, a bad checksum, a wrong version, then retail `q3dm1` against `retail-aas.tsv` |
| 14.3, T14.3 | Pass | `AASWorldTests`, `AASRoutingTests` (3): area at a point, areas along a trace, entity links, 5,000 seeded route queries on three retail maps (`retail-routing.tsv`) |
| 14.4 | Pass | `AASReachabilityBuildTests` (1: forced reachabilities, clusters and files on retail maps are id's), `AASRoutingTests` (clusters, travel times, alternative routes, the cache bound) |
| 14.5, T14.4 | Pass | `AASMovementTests` (2): predictions for 1,000 seeded starts against `retail-aas-movement.tsv` and `bots-movement.txt` |
| 14.6, T14.6, T14.7 | Pass | `BotBridgeTests` (5), `BotLibraryCallTests` (2: every import of `BotLibraryCall` has a handler), `BotMemoryLayoutTests` (1: structure offsets against `bot-layouts.txt`), `BotMatchTests` (1: T14.6, id's `server.c` with three bots for 2,000 frames, `retail-bot-match.txt`), `ElementaryActionsTests` (4), `BotLibraryImportTests`, `BotLibraryTests` (4) |
| 14.7, T14.5 | Pass | `IntelligenceTraceTests` (2: characters, weights), `ChatTraceTests` (2: chat matching and replies, `retail-bot-chat.tsv`), `GoalTraceTests` (2: goals, movement, weapons, `retail-bot-goals.tsv`, `retail-bot-ai.tsv`), `BotLibrarySetupTests` (2: the library on retail data) |
| 14.8 | Pass | `SinglePlayerTests` (5, T14.8): `spmap` makes the arena's bot at `g_spSkill`, postgame records the score and awards, `addbot` and `kick`, `bot_minplayers`, winning a tier records first place and the next tier |
| 14.9a–f, T14.8 | Pass | `Quake3GameTests`: `BotInputTests` (3), `BotNodeTests` (4), `BotDeathmatchTests` (4), `BotActivateTests` (6), `BotChatTests` (4), `BotTeamTests` (6). `Quake3ServerTests`: `NativeBotTests` and its extensions (6 tests: a match, nodes, chat, team deathmatch with leader orders, and capture the flag in two), each running the native module and the bytecode on retail maps and comparing every call and state |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md). This phase adds 87 rows.

## Tests

New `@Test` functions by target (a function that takes arguments runs once for each):

| Target | New tests | Files |
| --- | --- | --- |
| `Quake3BotLibraryTests` (new target) | 27 | 32 |
| `Quake3GameTests` | 27 | 6 |
| `Quake3ServerTests` | 15 | 10 (with 2 changed files adding 2 more tests) |
| `Quake3HostTests` | 5 | 1 |

T14.8 is `NativeBotTests` (6 functions) and `BotMatchTests` is T14.6 (1 function); both need retail data and are
tagged `.retailData`. Totals: 627 package tests under Metal validation, all passing, 8 skipped (see Result).

## Known limits

- `MISSIONPACK` paths in `ai_*.c` (obelisk, harvester, 1FCTF, kamikaze, invulnerability) wait for Phase 17.
- `WindowsRandom` has no test of its own: it is pinned by every replay that seeds `botrandom` and by the Noise
  tables (`WaveTables`).
- The retail-data tests that need `Game3` are skipped where it is absent.

## Found and fixed

F-13 is a check of this audit, fixed. F-14 to F-19 are faults Phase 14's integration found and fixed before it. F-20 is a gate run's.

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-13 | S9 | `Engine/Tests/Quake3BotLibraryTests/AASReplay+Routes.swift` had its SPDX line after the imports, not first | Fixed: moved to the first line |
| F-14 | T14.8 | `spawnClient` never set `ps.clientNum` (`g_client.c`), a 7.7 fault that shows only with a second client: every bot's entity claimed client 0 | Set as id sets it |
| F-15 | T14.8 | id's `G_Damage` normalises the caller's direction in place, so each later shotgun pellet or rail hit pushes along the normalised vector; the native game normalised a copy, a 1-ULP velocity difference | `damage` returns the direction as id leaves it, and the shotgun and railgun pass it to the next hit |
| F-16 | T14.8 | `BotAimAtEnemy` stores the visibility in an `int`, so any fog dimming counts as not visible; the native port tested the float | Truncated as id does |
| F-17 | T14.8 | id adds `level.previousTime` to a float and then truncates, which can round up a millisecond; the native game truncated first (missile bounces, item physics, a powerup's first spawn) | Summed in `Float`, then truncated |
| F-18 | T14.6, T14.5 | id builds `be_ai_goal.c` with `UNDECIDEDFUZZY`, so goal choice uses `FuzzyWeightUndecided`, which draws from the library's random numbers; the port used the plain weight. Found by `GoalTraceTests` | `chooseLongTermGoal` and `chooseNearbyGoal` use the undecided weight |
| F-19 | T14.8 | `BotInitLevelItems` traces with pass entity -1; the server refused the number and the bytecode run dropped with `invalidAddress`. id's server reads the owner from the word before the entities (0 in retail `qagame.qvm`) | Read as id does for bytecode; the native module has no owner there (`DIFFERENCES.md`) |
| F-20 | T12.9 | The first `verify.sh` run failed T12.9 on one source of 44,867 (a new sound at frame 350 without its OpenAL match): `parity.sh` had re-recorded `captures/openal.txt` at the same time, on a loaded machine, and OpenAL frees sources on the device's clock | Re-recorded alone, T12.9 passes (43,824 of 44,919 sources matched); `verify.sh` run again, alone. Record `openal.txt` on an idle machine |

## Open items for the owner

- Phase 14's tests under Thread Sanitizer, and the rest of Phase 13's (L-6), run at Phase 15's gate (L-7).
