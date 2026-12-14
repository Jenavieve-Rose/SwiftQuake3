<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 1 audit: core runtime

Run on 14 December 2026 against the working tree that becomes the commit `Phase 1: core runtime`.
Checklist: design doc 7.4 (S1–S10) and Phase 1's own items (A1.1–A1.3).

Tools: macOS 27.2, Xcode 27.2 (its Swift is 6.4.2), the `swift` on the path is 6.4.3. `Scripts/verify.sh`
compiles the package with both.

## Result

**Clean, after two fixes.** 76 package tests: 75 pass, and T0.3 stays deferred to Phase 2 (ledger L-1).
No Phase 1 test needs retail data.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 from an empty build folder, and now fails on any build warning (fix F-1). Debug and Release apps are `arm64` only |
| S2 | Pass | The lint step of `verify.sh` prints nothing |
| S3 | Pass | A search of `Engine/Sources` and `App` finds no `try!`, `as!`, `fatalError`, `precondition` (after fix F-2), force unwrap, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression |
| S4 | Pass | Review against 5.3. A missing variable, token, event or key is `nil`, not a sentinel. Flags and catchers are option sets. The limits are named constants (A1.2). No globals (A1.3) |
| S5 | Pass | Review. Calls read as `variables.set("sv_fps", to: "20", by: .player)`, `clock.advance(to: now, pacing: pacing)` and `bindings[.mouse1] = "+attack"` |
| S6 | Pass | Longest Swift file: `ConsoleVariables.swift`, 280 lines. No function is longer than 40 lines |
| S7 | Pass | `BinaryReader` is the phase's only decoder. `BinaryReaderTests` read past the end, outside a section, with negative counts and without a terminator, and check the file, section and offset of the error |
| S8 | Pass | Success paths and edge cases replay traces of id's code; limits are tested at and beyond their edge. Fourteen faults were planted in the Commands and Host code: thirteen made a test fail, and one did not compile, so it showed nothing. The ledger is unchanged |
| S9 | Pass | Every source file has the SPDX line, the capture scripts included. No file git would commit is of a game-data type. The fixtures hold what id's GPL code printed for inputs written here |
| S10 | Pass | `Scripts/check-imports.sh` passes. Every id file cited exists in `Quake-III-Arena/code`. No Swift file mentions ioquake3, and none of the port's 3,510 distinct lines of 30 characters or more occurs in `ioq3-main/code` |

## Phase 1 items

| Id | Result | Evidence |
| --- | --- | --- |
| A1.1 | Pass | `ConsoleVariableFlags`, `ConsoleVariableHandle`, `KeyCode`, `KeyCatchers` and `SystemEvent.Kind` are types. Names are text only where a console line, a script or a saved file gives them. `KeyCode` is a struct with named constants, not the enum the doc's 1.6 names, because `bind 0xf8` makes every byte a key |
| A1.2 | Pass | `CommandBuffer.capacity` (`MAX_CMD_BUFFER`) and `.lineSize` (`MAX_CMD_LINE`), `CommandArguments.maximumCount` (`MAX_STRING_TOKENS`), `ConsoleVariables.capacity` (`MAX_CVARS`), `StartupLine.maximumCount` (`MAX_CONSOLE_LINES`), `EventQueue.capacity` (`MAX_PUSHED_EVENTS`) |
| A1.3 | Pass | No file-level variable, no `static var` with storage, no class and no actor in `Engine/Sources`. Everything is a value its owner holds. `swift test --sanitize=thread` reports no race; the same sanitizer does report a race planted in a small program on this Mac |

## Tests

All traces but `command-tokens.tsv` come from id's own C files (`Reference/idcapture.py`, the owner's decision
of 14 December 2026). `Scripts/parity.sh` reproduces all twelve pinned fixtures byte for byte.

| Id | Result | Evidence |
| --- | --- | --- |
| T1.1 | Pass | `HostTraceTests` with `host-clock.txt`: every row matches: 231 frame steps, `com_maxfps` 85 among them |
| T1.2 | Pass | `ConsoleTraceTests` with `command-tokens.tsv` and `command-buffer.txt`, the 16,384 / 1,024 / 1,024 limits included |
| T1.3 | Pass | `ScriptTokenizerTests` with `script-tokens.txt` |
| T1.4 | Pass | `ConsoleTraceTests` with `cvars.txt` and `cvar-limit.txt`; `ConsoleVariableTests` |
| T1.5 | Pass | `QuakeMathTraceTests` with `math.txt`: 1,000 seeded inputs per function and the 162 directions, compared as bit patterns |
| T1.6 | Pass | `ConsoleTraceTests` with `keys.txt` and `edit-field.txt`; `KeyTests` |
| T1.7 | Pass | `GameTextTests` (RFC 1320 vectors) and `GameTextTraceTests` (`Com_BlockChecksum`) |
| T1.8 | Pass | `ConfigurationTests`: a saved file, run in a second console, gives the same bindings and archived values. `HostTraceTests` with `startup.txt` checks the file's text |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S1 | Fifteen warnings (`SendableMetatypes`) in the console's built-in commands. This diagnostic stays a warning even when the package treats all of them as errors, so `verify.sh` passed | `CommandContext` requires `SendableMetatype`. `verify.sh` builds from nothing and fails on any build warning; it was seen to fail before the fix |
| F-2 | S3 | Asking for a key outside id's range, such as a sixth mouse button, stopped the program | The result is optional, with a test. `KeyCode.mouse1` to `.mouse5` name the ones that always exist |

Also added: `verify.sh` runs the engine tests under Thread Sanitizer, which the doc asks of every gate since D-11.

## Carried forward

- T0.3 re-runs at the Phase 2 gate (L-1).
- `exec` gets its scripts from a method the console's owner supplies; the file system takes over in Phase 2.
- `EventQueue` has no packet event yet (Phase 6), and nothing posts to it from another thread until Phase 13.
