<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 0 audit: project foundation

Run on 9 December 2026 against the working tree that becomes the commit `Phase 0: project foundation`
(54 files with this record). Checklist: design doc 7.4 (S1–S10) and Phase 0's own items (A0.1–A0.3).

Tools: macOS 27.2.1, Xcode 27.2 (its Swift is 6.4.2), the `swift` on the path is 6.4.3, cmake 4.5.1.
`swift build` and `swift test` therefore compile the package with 6.4.3 and `xcodebuild` compiles
it again with 6.4.2; both run in `Scripts/verify.sh`, so the code is proven on both.

## Result

**Clean, after four fixes.** Every check passes. One test, T0.3, stays deferred to Phase 2
(ledger L-1), which the gate rule allows.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 with no `warning:` line in its log. Debug and Release app binaries and the release `q3tool` are `arm64` only (`lipo -archs`). `swiftLanguageModes: [.v6]` in the package, `SWIFT_VERSION = 6.0` in both Xcode targets |
| S2 | Pass | `swift format lint --strict --recursive` over the package manifest, `Engine/Sources`, `Engine/Tests`, `App` and `AppTests` prints nothing |
| S3 | Pass | No `try!`, `fatalError`, `preconditionFailure`, `as!`, force unwrap, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression anywhere in `Engine/Sources` or `App` |
| S4 | Pass | Reviewed every Swift file against 5.3. Game-data state is an enum with associated values (`GameDataFolder`), not flags or sentinels. The only numbers are named and cite their id origin: `BaseGame.idArchiveCount` (`NUM_ID_PAKS`), `EngineIdentity.networkProtocolVersion` (`PROTOCOL_VERSION`). No globals: the launcher's one model object is created by the app and passed to its view |
| S5 | Pass | Public names read as sentences at the call site: `BaseGame.missingIDArchives(in:)`, `RetailData.locateDirectory(environment:searchingUpwardFrom:)`, `ByteBuilder.append(text:paddedTo:)`, `GameDataFolder.evaluate(_:)`. No abbreviation beyond `id`, `pak` and `baseq3`, which are the game's own words |
| S6 | Pass | Longest Swift file: `RetailDataTests.swift`, 88 lines. Longest function: 23 lines (`LaunchView.body`). Harness: `sq3_capture.c` 210 lines, longest function 40 after fix F-2 |
| S7 | Not applicable yet | Phase 0 has no decoder. The nearest thing, classifying a data folder, is tested with missing and partial input (`BaseGameTests`, `RetailDataTests`, `GameDataFolderTests`). First applies to `BinaryReader` in Phase 1 |
| S8 | Pass | 16 tests: 15 pass, 1 deferred. Success paths (a complete folder is found, both folder shapes are accepted, the retail folder is recognised), bad input (an empty folder, one archive missing, a bad override), boundaries (text shorter than, exactly filling and longer than a fixed-width field, and a zero-width field, after fix F-4). Ledger is current: its one row, L-1, is T0.3 |
| S9 | Pass | Every `.swift`, `.sh`, `.py`, `.c`, `.h`, `.yml` and `.md` file that git would commit carries the SPDX line (after fix F-1). None of the 54 files is game data: no `.pk3`, `.qvm`, `.bsp`, `.aas`, `.md3`, `.roq`, `.wav`, `.tga`, `.jpg`, demo, config or shader script; the largest file is the design doc snapshot. The two fixtures are a build description and the tokens of an input file written for this project. `.gitignore` blocks the game-data types and folders |
| S10 | Pass | `Scripts/check-imports.sh` passes and its self-test rejects a planted `import SDL2`. No Swift file mentions ioquake3. All 17 id source files cited in comments exist in `Quake-III-Arena/code`. Copy check: see A0.3 |

## Phase 0 items

| Id | Result | Evidence |
| --- | --- | --- |
| A0.1 | Pass | **Package:** a verbose build shows all 18 modules (13 engine modules, `q3tool`, test support, 3 test targets) compiled with `-swift-version 6`, the four upcoming features (`ExistentialAny`, `MemberImportVisibility`, `InferIsolatedConformances`, `NonisolatedNonsendingByDefault`), `-strict-memory-safety`, `-warnings-as-errors` and `-target arm64-apple-macos27.0`. **Xcode:** `-showBuildSettings` for `SwiftQuake3` and `SwiftQuake3Tests` shows the same settings, strict concurrency `complete`, `ARCHS = arm64`, deployment target 27.0 |
| A0.2 | Pass | The scheme lists all four test targets, none marked skipped, and `xcodebuild test` runs every package test that `swift test` runs, plus the app's four (16 in all). The only disabled test is T0.3 (ledger L-1). The eleven modules without a test target hold comments only. Now enforced by `Scripts/check-test-targets.sh` in `verify.sh` (fix F-3) |
| A0.3 | Pass | `Reference/build.py` reads only `ioq3-main` (checked against a pinned SHA-256 of its build inputs), `Reference/capture` and `Reference/patches`, and builds in a copy; `ioq3-main` is never written to. Of the 259 distinct lines of 30 or more characters in the port's Swift, none occurs in `ioq3-main/code`. `Engine` and `App` contain no C, Objective-C or header file. The client links the SDL2 installed on the Mac; SDL is not linked or imported by the port |

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T0.1 | Pass | `verify.sh`: package and app build, Debug and Release, arm64 |
| T0.2 | Pass | `RetailDataTests`: found, missing archive, override |
| T0.3 | Deferred to Phase 2 | `.disabled("Needs Phase 2: …")`, ledger L-1 |
| T0.4 | Pass | The files `git add -A` would commit were exported with `git checkout-index` into an empty folder, and `Scripts/verify.sh` exited 0 there, including the check that the exported Xcode project matches `project.yml`. Nothing was committed to do this |
| T0.5 | Pass | `Scripts/check-imports.sh --self-test` |

`Scripts/parity.sh` also passes from a clean build: the reference reproduces `reference-identity.tsv`
and `command-tokens.tsv` byte for byte, and both binaries are free of fused multiply-add instructions.

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S9 | `README.md` had no SPDX line | Added |
| F-2 | S6 | `SQ3_Tokens_f` in the harness was 49 lines | Row writing moved to `SQ3_WriteTokenRow`; the reference was rebuilt and still reproduces both fixtures |
| F-3 | A0.2 | Nothing stopped a later phase from adding code to a module without tests, or a test target that the Xcode scheme does not run (the scheme lists package test targets by hand) | New `Scripts/check-test-targets.sh`, run by `verify.sh`. Proven with a planted source file and a planted test folder: it reports both and exits 1. `verify.sh` also runs `q3tool` and checks its banner, since the executable has no test target of its own |
| F-4 | S8 | `ByteBuilder`'s fixed-width text was tested shorter and longer than its field, but not at the boundary | Added a test for text that exactly fills the field and for a zero-width field |

## Carried forward

- T0.3 re-runs at the Phase 2 gate (L-1).
- S7 first applies in Phase 1.
- The reference client has only printed its version so far; its first real use is Phase 8.
