<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 4 audit: collision

Run on 14 December 2026 against the working tree that becomes the commit `Phase 4: collision`.
Checklist: design doc 7.4 (S1–S10) and Phase 4's own items (A4.1–A4.3).

Tools: macOS 27.2, Xcode 27.2, and the `swift` on the path is 6.4.3.

## Result

**Clean, after five fixes.** 183 package tests pass, the one that debug builds skip (T3.8) in the release step. Unoptimised builds compare one retail map of the 36, and
`verify.sh`'s release step compares them all. The retail tests ran against the owner's data.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 from an empty build folder, without a build warning |
| S2 | Pass | The lint step of `verify.sh` prints nothing |
| S3 | Pass | A search of `Quake3Collision` finds no `try!`, `as!`, `fatalError`, `precondition`, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression |
| S4 | Pass | Review against 5.3. What a trace is against is the enum `ClipModel` instead of a number, curve options and contents are option sets, and a trace that hit no plane has none |
| S5 | Pass | Review. Calls read as `map.trace(query, using: &workspace)`, `map.contents(at: eye)` and `areas.areConnected(player.area, door.area)` |
| S6 | Pass | Every source file is under 300 lines, and no function has more than 40 |
| S7 | Pass | `DamagedCollisionTests`: a map with bytes changed throughout gives an error or a map that can be traced, and a tree 50,000 nodes deep and leafs that share huge lists do no harm (F-1, F-2) |
| S8 | Pass | Traces of id's own code cover the module. Thirty-nine faults were planted one at a time. The tests catch thirty-six, some only since this audit (F-3). The other three change no result: one was in a comparison that can't take effect in id's code either and is gone, one is in an entry that nothing reads, and one only saves time |
| S9 | Pass | Every source file has the SPDX line. No file git would commit is of a game-data type. `collision.txt` is of a made-up map; the retail fixture has only names, counts, sizes and checksums |
| S10 | Pass | `Scripts/check-imports.sh` passes. Every id file cited exists in `Quake-III-Arena/code`. None of the module's distinct lines of 30 characters or more occurs in `ioq3-main/code` |

## Phase 4 items

| Id | Result | Evidence |
| --- | --- | --- |
| A4.1 | Pass | The module has no global or static variable. `CollisionMap` is a `Sendable` struct of constants. `TraceWorkspace` can't be copied and is passed in. Traces at the same time give what one after the other gives, and the tests run clean under Thread Sanitizer |
| A4.2 | Pass | All are in `CollisionEpsilon`, each with the id file it comes from. Only `SURFACE_CLIP_EPSILON` is in `cm_local.h`; the others are in `cm_trace.c`, `cm_patch.h` and `cm_patch.c`. No other number with a fraction occurs but halves, and the 1.5 of id's square root |
| A4.3 | Pass | Measured with the allocator's own log in a release build: 480,000 traces of boxes and capsules on q3dm1, q3dm6, q3dm11 and q3dm17 allocate nothing after the first on each map. A trace takes 0.4 to 1.4 µs |

## Tests

`Scripts/parity.sh` reproduces all twenty-two pinned captures, two of them new.

| Id | Result | Evidence |
| --- | --- | --- |
| T4.1 | Pass | `CollisionRoomTests` by hand, and `CollisionTraceTests` with `collision.txt` |
| T4.2 | Pass | `CollisionTraceTests`: planes, facets and borders of every curve of the made-up map, bit for bit. `RetailCollisionTests` does the same for all 36 maps |
| T4.3 | Pass | `RetailCollisionTests`: 10,000 traces of a box and 10,000 of a capsule on each of q3dm1, q3dm6 and q3dm17, and fewer on the other 33. Fractions, positions and planes are all bit-exact, which is more than the doc asks |
| T4.4 | Pass | `CollisionTraceTests`: moved and turned parts of the map, boxes and capsules. On q3dm6 and q3dm17 also the map's own parts |
| T4.5 | Pass | `AreaConnectionsTests` by hand, and 16 changes of portals in `collision.txt` |
| T4.6 | Pass | `RetailCollisionTests`: the checksums of all 36 maps |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S7 | Following the tree by recursion, as id does, used up a task's stack on a map 1,024 nodes deep. id's maps have 75 at most, but a map can come from a server | A list in the workspace, in the same order. There is no limit, and no difference in speed |
| F-2 | S7 | Every leaf had its own copy of its list, so a small file whose leafs share one could take gigabytes | The leafs share the file's lists |
| F-3 | S8 | Nothing noticed a wrong side of a facet's border, or the limits on planes and facets | Two more curves in the capture, and a test for each limit |
| F-4 | S1 | The map checksum made the test that damages every byte of a map take minutes under Thread Sanitizer | That test's map has no light map, and MD4 allocates nothing. It is as fast as before in release builds, and more than twice as fast in debug |
| F-5 | T4.4 | With a turned model, id's results have zeros of either sign where there is no plane | The capture leaves the signs out; the port has no plane there |

## Carried forward

- The doc's `ClipModelHandle` is for the numbers that game modules use. It arrives with their bridge (Phase 7); in
  the engine a `ClipModel` says what it is.
- id's map cache by name, and the entity text as the game reads it (`CM_EntityString`), arrive with the server.
- `CM_DrawDebugSurface` arrives with the renderer, if it is wanted. `CM_BoxBrushes` has no callers and isn't ported.
- Messages that id prints only for developers while it builds curves are left out.
