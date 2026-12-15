<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 8 audit: client and demos

Run on 15 December 2026 against the working tree that becomes the commit `Phase 8: client and demos`.
Checklist: design doc 7.4 (S1–S10) and Phase 8's own items (A8.1–A8.3).

Tools: macOS 27.2.1, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

**Clean, after eight fixes.** Of the 362 package tests, 357 pass. Four are deferred: three to Phase 15 (ledger L-2
and L-3) and one to Phase 13 (L-4, new). One more runs only in `verify.sh`'s release step, where it passes. The retail
tests ran against the owner's data.

The native `cgame` (8.8a to 8.8e, 83 files, about 13,000 lines) plays `demos/four.dm_68` to the same render and sound
calls as the retail bytecode, normally and as a `timedemo`. A demo never predicts: id's `CG_PredictPlayerState`
interpolates during playback. So the prediction half of 8.8b has a deferred test that needs Phase 13's local game
(L-4).

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass, after F-6 | `Scripts/verify.sh` exits 0 without a build warning, Debug and Release, arm64 only |
| S2 | Pass | `swift format lint --strict` prints nothing |
| S3 | Pass | A search of `Quake3Client` and `Quake3Game` finds no force unwrap, `try!`, `as!`, `fatalError`, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression. Bytecode memory is reached only through `VMMemory` |
| S4 | Pass | Review against 5.3. The connection state, client game and UI imports and exports, local-entity kinds, events, weapons and media are enums; `LoadedClientGame` is a `~Copyable` enum of bytecode or native module, as the server's `LoadedGame` is; media handles are named key paths into `MediaShaders` and its siblings, not offsets |
| S5 | Pass | Review. Calls read as `try client.connect(to: .loopback)`, `try register([.shader(\.white, "white")])` and `client.updateScreen { kind, command, values in … }` |
| S6 | Pass, after F-1 and F-5 | Every source file is under 300 lines; the longest are `GameClient.swift`, 299, and `RecordingRenderer.swift`, 294. The largest debug stack frame is `predictPlayerState`'s, 73 KB (F-1) |
| S7 | Pass | Demos and packets are decoded with checked reads: the damaged-demo capture (truncated, corrupt and oversized messages) gives id's errors with their offsets (T8.6), and parsing takes deltas from dropped and too-old frames (T8.2). What the cgame passes the client is checked before use (`ClientImportTests`) |
| S8 | Pass, after F-8 | Every chunk has a test against id's code or the retail bytecode, with retail data. The ledger is current: L-4 holds the prediction test |
| S9 | Pass | All 144 source files of the phase start with the SPDX line. No fixture holds retail bytes: the captures hold call lines, numbers and checksums, and the tests read the demo from the owner's data |
| S10 | Pass | `Scripts/check-imports.sh` passes. Every id file a comment cites exists in `Quake-III-Arena/code`, except `client_renderer.c` and `client_sound.c`, which are this project's capture harness in `Reference/id` and are cited as such. None of the 6,640 distinct lines of 30 characters or more occurs in `ioq3-main/code`, and no comment names ioquake3 |

## Phase 8 items

| Id | Result | Evidence |
| --- | --- | --- |
| A8.1 | Pass | `Quake3Client` depends on `Quake3Game`, `Quake3Networking`, `Quake3VM`, `Quake3Collision`, `Quake3Assets`, `Quake3FileSystem`, `Quake3Commands` and `Quake3Foundation`; never on `Quake3Server`. The two meet only at `LoopbackTransport` (`Quake3Networking`) and, from Phase 15, UDP |
| A8.2 | Pass | `ClientLevel`'s snapshots (32), commands (64) and parsed entities (2,048) are fixed rings indexed with their masks, as `cl_parse.c` does; reliable commands are a 64-entry ring too |
| A8.3 | Pass | `GameClient` holds `renderer: any SceneRenderer` and `sound: any SoundSystem` and reaches them only through those protocols; the native cgame reaches them through `ClientGameSceneServices`. `RecordingRenderer` and `RecordingSoundSystem` are made only by tests |

## Faults planted

Each fault was put in alone, the test named was run, and the file was put back.

| Fault | Caught by |
| --- | --- |
| The centre-print line is 144, not the 143 that lcc folds from `SCREEN_HEIGHT * 0.30` | T8.7: both demo runs |
| `RotatePointAroundVector` takes one folded radians-per-degree constant, not `DEG2RAD`'s two single-precision steps | T8.7: both demo runs |
| The railgun's fire sound is `railgf1b.wav`, not `railgf1a.wav` | T8.7: both demo runs |

## Tests

`Scripts/parity.sh` reproduces all 43 pinned captures.

| Id | Result | Evidence |
| --- | --- | --- |
| T8.1 | Pass | `ConnectionStateTests`: refused and timed-out connects |
| T8.2 | Pass | `retail-demo.txt` and `retail-damaged-demos.txt`: id's parse of every snapshot, with deltas from dropped and too-old frames |
| T8.3 | Pass | `client-input.txt`: user commands from scripted keys, mouse and joystick, equal to id's |
| T8.4 | Pass | `ClientImportTests`: every cgame and UI import has a handler |
| T8.5 | Pass | `retail-demo.txt`: `four.dm_68` played headless; render and sound calls equal id's client |
| T8.6 | Pass | `retail-timedemo.txt` (frame count) and `retail-damaged-demos.txt` (errors with offsets) |
| T8.7 | Pass | `ClientTraceTests`, "The native cgame plays four.dm_68 to the bytecode's render and sound calls, normally and timed": every line equal, through every chunk 8.8a to 8.8e. Prediction proper waits for Phase 13 (L-4) |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md); this phase adds eight rows.

## Known limits

- `RecordingRenderer` returns no mark fragments until Phase 11 ports them, so both cgames lay no marks in the tests.
  The calls that ask for fragments are compared; the marks themselves are not.

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S6 | Debug builds gave `registerGraphics`, `registerSounds` and `registerWeaponEffects` stack frames of 348, 345 and 160 KB, which overflowed a test thread | Media are registered from tables of `MediaEntry` in id's order, and weapon effects one function per weapon |
| F-2 | T8.7 | Missile axes and mark directions differed: `RotatePointAroundVector`'s inverse matrix was transposed, and `DEG2RAD` was one folded constant | id's matrix, and its two single-precision steps |
| F-3 | T8.7 | A rail impact was drawn as a lightning-gun impact: the event read a stale copy of the entity's weapon | `EV_RAILTRAIL` names the railgun, as `cg_event.c` does |
| F-4 | T8.7 | Centre prints were one pixel high: `SCREEN_HEIGHT * 0.30` is folded in double by lcc, then truncated to 143 | `obituaryLine` is 143, with a comment saying why |
| F-5 | S6 | Six files were over 300 lines | Split along id's seams: exports from imports, scene services from state, queries from the recorder |
| F-6 | S1 | The Xcode project was stale: the scheme lacked `Quake3ClientTests` | Regenerated with `xcodegen generate` |
| F-7 | Parity | `reproduce.py` wrote the client traces over the server's `clients` capture and stopped | The client traces have their own name |
| F-8 | S8 | No test covers 8.8b's prediction, because a demo never predicts | `nativePredictionMatchesBytecode`, disabled until Phase 13, in ledger row L-4 |
