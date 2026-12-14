<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 3 audit: game data

Run on 14 December 2026 against the working tree that becomes the commit `Phase 3: game data`.
Checklist: design doc 7.4 (S1–S10) and Phase 3's own items (A3.1–A3.4).

Tools: macOS 27.2, Xcode 27.2, and the `swift` on the path is 6.4.3.

## Result

**Clean, after four fixes.** 154 package tests pass. One is skipped in unoptimised builds, where it takes
minutes, and runs in `verify.sh`'s release step. The retail tests ran against the owner's data.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 from an empty build folder, without a build warning |
| S2 | Pass | The lint step of `verify.sh` prints nothing |
| S3 | Pass | A search of `Quake3Assets` finds no `try!`, `as!`, `fatalError`, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression |
| S4 | Pass | Review against 5.3. Surface kinds, blends, waves and colour sources are enums, flags are option sets, and an index that can be missing is optional |
| S5 | Pass | Review. Calls read as `assets.image(at: path)`, `library.definition(named: name)` and `model.tag(named: "tag_weapon", frame: 0)` |
| S6 | Pass | Longest source file of the phase: `JPEGHeader.swift`, 239 lines. Two functions are a little over the guideline of 40 lines, at 45 and 44: both read or join a file from top to bottom |
| S7 | Pass | Maps, models, TGA, JPEG and sounds were cut short and had bytes changed throughout. Each gives an error with file, section and offset, or a value, and never a crash |
| S8 | Pass | Traces of id's own decoders cover every format but maps, which have tests by hand. Seventeen faults were planted one at a time. Two change nothing a valid file can show. The tests catch the other fifteen, three of them only since this audit (F-3) |
| S9 | Pass | Every source file has the SPDX line. No file git would commit is of a game-data type. The fixtures hold generated data; the retail one has only counts, sizes and checksums |
| S10 | Pass | `Scripts/check-imports.sh` passes. Every id file cited exists in `Quake-III-Arena/code`. None of the module's distinct lines of 30 characters or more occurs in `ioq3-main/code` |

## Phase 3 items

| Id | Result | Evidence |
| --- | --- | --- |
| A3.1 | Pass | Decoders take `[UInt8]`. `Data` occurs in two lines of `JPEGImage.swift`, which only convert to and from it |
| A3.2 | Pass | Review of every reservation. Map and model counts are checked against their section's size first, and pictures against the bytes left in the file and a largest size |
| A3.3 | Pass | Every asset is a `Sendable` struct whose properties are `let`, or can be set only inside the module while a material is parsed |
| A3.4 | Pass | Each task gets its own path and returns a value. The one shared object is `GameFileSystem`, behind a `Mutex`. `AssetLoaderTests` cancels loads with and without tasks, and the tests run clean under Thread Sanitizer |

## Tests

`Scripts/parity.sh` reproduces all twenty pinned captures, four of them new.

| Id | Result | Evidence |
| --- | --- | --- |
| T3.1 | Pass | `MapTests` with `BSPBuilder` |
| T3.2 | Pass | `DamagedMapTests`: 25 bad numbers, broken lumps, headers and entities, each with the offset of the damage |
| T3.3 | Pass | `AssetTraceTests` with `assets-images.txt`, and `ImageTests`. TGA and baseline JPEG equal id's decoders byte for byte |
| T3.4 | Pass | `AssetTraceTests` with `assets-models.txt`, and `ModelTests` |
| T3.5 | Pass | `AssetTraceTests` with `assets-materials.txt`, and `MaterialTests` for the lines of warnings |
| T3.6 | Pass | `AssetTraceTests`, `SoundTests` and `ModelTests` |
| T3.7 | Pass | `RetailAssetTests`: 1,919 images, 372 models, 288 skins, 614 sounds and 1,434 materials are what id's decoders make of them, with the same warnings. All 36 maps decode, and the counts are those of 3.3 |
| T3.8 | Pass | `RetailAssetTests`: the same assets with `com_parallel` 0 and 1. In the gate's release build, 0 took 16.1 s and 1 took 7.5 s |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | T3.6 | A font kept the name in its file, where id puts the file's path | It has the path |
| F-2 | T3.8 | Reading the material scripts took 0.4 s, most of it asking the disk for loose files that aren't there | A quicker question first: 0.2 s |
| F-3 | S8 | No test noticed a wrong bit beyond the first seven clusters of a map, a JPEG of no height, or TGA type 1 with 24 bits | A test for each |
| F-4 | A3.2 | ImageIO's picture was unpacked before its size was checked | The check comes first |

## Design doc corrected

- The doc said that ImageIO decodes JPEG, within ±2 of id's decoder. It doesn't come that close: 1,088 of the
  game's 1,132 files differ by more, by up to 73. So the part of `jpeg-6` that the game uses is ported, and ImageIO
  reads only the kinds of JPEG that id's decoder can't. With the owner's agreement the table in 3.1, the table in
  6.2, chunk 3.3 and risk R10 now say so.

## Carried forward

- Building GPU resources from materials (`FinishShader`) arrives with the renderer.
- Resampling sounds to the output's rate arrives with the audio.
- Videos (RoQ) and the bots' maps (AAS) arrive in their own phases.
- Loading a map reads every material script each time. A game that changes maps can keep the result.
