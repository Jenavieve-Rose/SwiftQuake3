<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 7 audit: server

Run on 15 December 2026 against the working tree that becomes the commit `Phase 7: server`.
Checklist: design doc 7.4 (S1–S10) and Phase 7's own items (A7.1–A7.4).

Tools: macOS 27.2.1, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

**Clean, after seven fixes.** Of the 351 package tests, 347 pass, 3 are deferred to Phase 15 (ledger L-2 and L-3), and
one runs only in `verify.sh`'s release step, where it passes. The retail tests ran against the owner's data.

Two rows stay open for that reason, as T0.3 did in Phase 0: T7.8, whose comparison with id's own server needs
64 clients with challenges, and T7.9, whose second player needs one too. Everything else in both rows passes.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 without a build warning, Debug and Release, arm64 only |
| S2 | Pass | `swift format lint --strict` prints nothing |
| S3 | Pass | A search of `Quake3Server` and `Quake3Game` finds no force unwrap, `try!`, `as!`, `fatalError`, `precondition`, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression. VM memory is reached only through `VMMemory` |
| S4 | Pass | Review against 5.3. Entities' think, touch, use, reached, blocked, pain and die functions are enums of actions, not function pointers; game types, teams, flag statuses, team sounds, means of death and spawn functions are enums; handles are `GameEntityHandle`, never raw addresses; id's constants have names that cite id's |
| S5 | Pass | Review. Calls read as `try game.damage(target, inflictor: shooter, attacker: shooter, …)`, `try server.spawn("q3dm1", frameTime: 0)` and `try services.sendServerCommand(text, to: nil, in: &self)` |
| S6 | Pass, after F-3 | Every source file is under 300 lines; the longest is `NativeGame+MoverPush.swift`, 294. The longest functions are 45 lines, as Phase 3 allowed: `G_Damage`, `PM_WalkMove`, `ClientCommand` and the player state's `write` |
| S7 | Pass | The phase adds no decoder of files. What the server reads from the module is checked before use (A7.2): `GameBridgeWorldTests` and `SharedEntityTests` have entities outside the memory and names that aren't parts, and `GameBridgeServerTests` clients outside the slots. Packets are Phase 6's, and the client captures have lost and repeated ones |
| S8 | Pass, after F-6 | Every chunk has a test against id's code or against the retail bytecode, with retail maps; malformed and boundary cases as S7 says. The ledger is current: L-3 now also holds the team frag bonuses (`NativeTeamTests`, "Two players on opposing teams frag each other around the flags as with the bytecode") |
| S9 | Pass, after F-4 | Every source file starts with the SPDX line. No fixture holds retail bytes: the captures hold numbers, sizes and checksums, and the native tests read the retail maps from the owner's data |
| S10 | Pass | `Scripts/check-imports.sh` passes. Every id file a comment cites exists in `Quake-III-Arena/code`. None of the 6,545 distinct lines of 30 characters or more in the two modules occurs in `ioq3-main/code`, and no comment names ioquake3 |

## Phase 7 items

| Id | Result | Evidence |
| --- | --- | --- |
| A7.1 | Pass | `Quake3Server` depends on `Quake3BotLibrary`, `Quake3Game`, `Quake3Networking`, `Quake3VM`, `Quake3Collision`, `Quake3Assets`, `Quake3FileSystem`, `Quake3Commands` and `Quake3Foundation`, and `Quake3Game` on fewer. Neither imports `Quake3Client`, the renderer, audio or Metal; the package's graph forbids it |
| A7.2 | Pass | Every handle comes from `GameState.entity(_:in:)` or `player(_:in:)`, which check the number; for bytecode they also check that the whole record lies in the module's memory, as `GameBridge.entity(_:in:)` does for an address the module passes. `ServerWorld.index(of:in:)` checks the number again (`SV_SvEntityForGentity`) |
| A7.3 | Pass, after F-2 | A dropped client becomes a zombie and keeps its slot, so the frame's loops stay valid; the module's `ClientDisconnect` runs inside the drop, through the same `inout` borrow, which Swift's exclusivity checks. The captures drop clients for kicks, lost commands, an overflow and time-outs, and `NativeTeamTests` drops one from inside the game's own frame (F-2) |
| A7.4 | Pass | The two parallel stages are `@Sendable` closures over immutable `Sendable` values (`SnapshotScene`, `SnapshotJob`, `SnapshotSettings`); they capture neither the bridge nor the server, and each returns its own client's frame or message, put back in client order. The compiler enforces it, and the tests run under Thread Sanitizer with `com_parallel` 0 and 1 |

## Faults planted

Each fault was put in alone, the tests named were run, and the file was put back.

| Fault | Caught by |
| --- | --- |
| A capture gives 6 points, not `CTF_CAPTURE_BONUS`'s 5 | `NativeTeamTests`: all four capture-the-flag maps |
| Armour takes 60% of damage, not `ARMOR_PROTECTION`'s 66% | `NativeCombatTests` |
| The world is halved three times, not `AREA_DEPTH`'s four | `WorldTraceTests`: 30 rows of id's differ |
| `pm_stopspeed` is 101, not 100 | `MovementTests` and `RetailMovementTests` |

## Tests

`Scripts/parity.sh` reproduces all 39 pinned captures.

| Id | Result | Evidence |
| --- | --- | --- |
| T7.1 | Pass | `WorldSectorsTests` |
| T7.2 | Pass | `ServerWorldTraceTests`: `world.txt`, id's traces |
| T7.3 | Pass | `server-game-state.txt`: the game states byte for byte, and the limits |
| T7.4 | Pass | `retail-server.txt`: four retail maps spawned by id's `server.c` |
| T7.5 | Pass | `retail-snapshots.txt`: 200 frames, 37 packets lost, every byte equal |
| T7.6 | Pass | `retail-commands.txt` |
| T7.7 | Pass | `retail-commands.txt` |
| T7.8 | Open (L-2) | `ServerParallelTests`: 64 players on `q3dm1` get the same packets both ways. The comparison with id waits for 15.2 |
| T7.9 | Open (L-3) | Native against bytecode, every row equal: `NativeGameTests` (7.7b), `NativePlayerTests` (7.7c), `NativeCombatTests` (7.7d), `NativeMapTests` (7.7e, six retail maps), `NativeTeamTests` (7.7f: team deathmatch, four capture-the-flag maps, a drop in the game's frame, the single-player podium); 7.7a is `MovementTraceTests` against id's C. The two-player cases wait for 15.2 |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | T7.9 | The native module forced team skins (`ForceClientSkin`), which id's 1.32b source has commented out; the bytecode sends the model as the client gave it | Taken out; `NativeTeamTests` shows it |
| F-2 | A7.3 | No test dropped a client from inside the game's frame: the captures' drops come between frames. id's game drops only for inactivity, which spares local players, or for a bot | A player that stops acknowledging overflows on the team overlay that `CheckTeamStatus` sends during the frame, in both modules |
| F-3 | S6 | Many functions in both modules and their tests were well over about 40 lines, the longest 67, and one test file was 302 lines | Split, mostly along id's own seams; the comparisons with the bytecode and id show nothing changed |
| F-4 | S9 | Two server files had imports above their SPDX line | The licence line is first |
| F-5 | T7.9 | Setting the first flag's status in capture the flag looked up status -1 and stopped the native module | `?` for that byte, as `DIFFERENCES.md` says |
| F-6 | S8 | The frag bonuses of 7.7f need a second player, and had no deferred test | `twoTeamsMatchBytecode`, disabled until 15.2, in ledger row L-3 |
| F-7 | S10 | `parity.sh` couldn't reproduce three server captures: with `developer` on, id prints the folder it runs in, a new temporary one each time | The capture writes that folder as `<work>` (`DIFFERENCES.md`, harness changes); the row was pinned again |

## Carried forward

- 15.2's challenges unblock T7.8's comparison with id and T7.9's two-player cases (L-2, L-3).
- Bots (`g_bot.c`, `ai_*.c`) are Phase 14: the native module stops with a drop that names the phase when one is
  asked for. *Team Arena*'s paths, such as pain functions, are Phase 17.
- No retail map has a `func_train`, so trains are ported but untested.
