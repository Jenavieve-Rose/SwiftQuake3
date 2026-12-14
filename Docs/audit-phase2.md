<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 2 audit: file system and PK3

Run on 14 December 2026 against the working tree that becomes the commit `Phase 2: file system and PK3`.
Checklist: design doc 7.4 (S1–S10) and Phase 2's own items (A2.1–A2.3).

Tools: macOS 27.2, Xcode 27.2, and the `swift` on the path is 6.4.3.

## Result

**Clean, after one fix.** 107 package tests pass and none is deferred or skipped: T0.3 is enabled again and
passes, which closes ledger entry L-1. The retail tests ran against the owner's data.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 from an empty build folder, without a build warning |
| S2 | Pass | The lint step of `verify.sh` prints nothing |
| S3 | Pass | A search of the phase's sources finds no `try!`, `as!`, `fatalError`, `precondition`, force unwrap, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression |
| S4 | Pass | Review against 5.3. A missing file is `nil` and a damaged one an error. Handles, modes, origins and references are types. The numbers id returns to its modules stay only where a module will read them (`seek`) |
| S5 | Pass | Review. Calls read as `files.contents(of: "default.cfg")`, `files.open("games.log", for: .appending)` and `files.listFiles(in: "maps", extension: ".bsp")` |
| S6 | Pass | Longest file of the phase: `FileReplay.swift` (tests), under 270 lines. No function is longer than 40 lines |
| S7 | Pass | The decoder is the ZIP reader. Every wrong size, count, checksum, flag and header tried gives an error with file, section and offset. Each byte of an archive was also inverted in turn: the result is an error or the true contents |
| S8 | Pass | Traces of id's `files.c` and `unzip.c` cover success paths and edge cases. Twelve faults were planted one at a time, and each made a test fail |
| S9 | Pass | Every source file has the SPDX line. No file git would commit is of a game-data type. The fixtures hold generated data and what id's GPL code printed |
| S10 | Pass | `Scripts/check-imports.sh` passes. Every id file cited exists in `Quake-III-Arena/code`. No file in `Engine/Sources` or `App` mentions ioquake3, and none of the port's 3,665 distinct lines of 30 characters or more occurs in `ioq3-main/code` |

## Phase 2 items

| Id | Result | Evidence |
| --- | --- | --- |
| A2.1 | Pass | `ZipDirectory` checks the directory's place and size against the file, and the entry count against the directory's size (46 bytes is the least an entry takes), before it reads or reserves anything |
| A2.2 | Pass | A search finds four calls in `Engine/Sources` and `App` that create or write a file or folder, all behind `FileSystemState.prepareToSave(at:)`. It refuses `..`, `::`, zero bytes and any link below the folder for saved files. That folder can't hold the player's data or lie inside it. The configuration is saved this way too, no longer to any folder it is given |
| A2.3 | Pass | `ZipEntryReader` never asks for more than the declared size, and reports a stream that goes on after it. A declared size that DEFLATE can't reach from the stored bytes (1,032 to 1) is refused when the archive opens |

## Tests

`Scripts/parity.sh` reproduces all sixteen pinned captures, four of them new.

| Id | Result | Evidence |
| --- | --- | --- |
| T0.3 | Pass | `RetailDataTests`: a modified, empty or broken `pak0.pk3` is rejected |
| T2.1 | Pass | `FileTraceTests` with `files-search.txt`; `GameFileSystemTests` |
| T2.2 | Pass | `GameFileSystemTests`: thirteen bad paths, refused by every call that takes one. An absolute path isn't refused: as in id's code it means one below the game's folders |
| T2.3 | Pass | `ZipArchiveTests` |
| T2.4 | Pass | `ZipArchiveTests` with `deflate.tsv`: 14 streams from zlib, 1 byte to 8 MB, whole and in pieces |
| T2.5 | Pass | `FileTraceTests` with `files-pure.txt` |
| T2.6 | Pass | `RetailArchiveTests`: the nine archives mount, with id's checksums and the file counts of 3.3. id's own `files.c` gave the same nine checksums |
| T2.7 | Pass | `GameFileSystemTests` and `RetailArchiveTests` compare a snapshot of the data folder before and after. After the full `verify.sh` no game file in `Game3` had a newer date |

Once, in a release build, every file of the owner's 13 archives was read, `missionpack` included: 7,361
entries, 1.35 GB, with no error. The routine test reads all of `pak1` to `pak8` and parts of `pak0`.

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | A2.2 | A link to a file that doesn't exist, in the folder for saved files, let an append create that file outside it | Saving refuses every link below that folder, with a test that failed before the fix |

Two rows of the design doc didn't match id's code and were corrected: archives come before loose files in the
same folder (2.3), and `files.c` takes paths of up to 255 bytes (2.4).

## Carried forward

- Comparing a client's archives with a server's, and downloads, arrive with 15.4.
- The modules' file calls (`FS_GetFileList` and the others) arrive with the modules, in Phases 7 and 8.
- The journal's files arrive with the host's event loop.
