<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 10 audit: Renderer II, the world

Run on 15 December 2026 against the working tree that becomes the commit `Phase 10: Renderer II: the world`, on
`main` after `Phase 9: renderer foundation` (`dc96220`). Checklist: design doc 7.4 (S1–S10) and Phase 10's own
items (A10.1–A10.4).

Tools: macOS 27.2.1, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

**Clean, after five fixes.** `Scripts/verify.sh` passes every step, with Metal API and shader validation on for the tests and once more under Thread Sanitizer. Of the 450 package tests, 443 pass; seven are skipped: four deferred (ledger L-2 to L-4, none new to the code) and three that run only in `verify.sh`'s release step, where they pass. The retail tests ran against the owner's data, and T10.5 ran against captures `parity.sh` had just made.

`Quake3MetalRenderer` is now 98 files, about 13,700 lines of Swift, MSL and one shared header. Phase 10 adds the
world: loading (`tr_bsp.c`), patches (`tr_curve.c`), visibility and culling (`tr_world.c`), the sorted draw list
(`tr_main.c`), lighting (`tr_light.c`), views and inline models (`tr_scene.c`), the final pass and `r_speeds`
(`tr_cmds.c`), a front end split into ranges that run at once, and a frame's last long render pass recorded in up to
four pieces at once.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 without a build warning, Debug and Release, arm64 only |
| S2 | Pass, after F-4 | `swift format lint --strict` prints nothing |
| S3 | Pass | No force unwrap, `try!`, `as!` or `fatalError` in the renderer. One `@unchecked Sendable`, `LanePieces` (`Commands/EncodingLane.swift`), marked `@unsafe` and documented: it carries a lane's encoder and argument table to the one thread that records into them, and the calling thread makes and ends them before and after. `unsafe` expressions are in 13 files, all where Metal hands over raw memory |
| S4 | Pass | Review against 5.3. Surfaces are `WorldSurfaceShape` cases; the sort key is `SortKey`, a `Comparable` struct ordered as id's packed integer (T10.3); handles are typed; lightmap selection is `LightmapSelection` |
| S5 | Pass | Review. Calls read as `frontEnd.render(view, scene:world:materials:models:screenHeight:)`, `ParallelStage.mapNow(ranges, isParallel:)`, `LightmapAtlas(uploads, largestSide:)` |
| S6 | Pass, after F-5 | Every source and test file is under 300 lines; the longest are `FramePlanner.swift`, 279, and `TextureReplay.swift`, 273 |
| S7 | Pass | Damaged maps are refused with the file, section and offset (Phase 3's reader); a face of more than 64 points, a fog index without fogs, and a frame past `MAX_DRAWSURFS` or the 32-light and 1,023-entity limits behave as id's (T10.3), departing only where id read past its arrays (`DIFFERENCES.md`) |
| S8 | Pass | Every chunk has a test against id's own code (T10.1 to T10.4, T10.7, bit for bit) or against a reference screenshot (T10.5). No test is newly deferred; the ledger is unchanged |
| S9 | Pass | Every renderer source, shader and test file starts with the SPDX line. `assets-world.txt` holds only `render.py`'s hand-made map; `retail-world.tsv` holds sizes and checksums; the views of q3dm1 stay in the git-ignored `Reference/captures` |
| S10 | Pass, after F-3 | `Scripts/check-imports.sh` passes. Every id file a comment cites exists in `Quake-III-Arena/code`, except `assets_world.c` and `assets_view.c`, the capture harness in `Reference/id` |

## Phase 10 items

| Id | Result | Evidence |
| --- | --- | --- |
| A10.1 | Pass, after F-1 and F-2 | The view's ring of draw surfaces is made once at `MAX_DRAWSURFS`; culling candidates, the planner's batches and the encoder's resolved passes are emptied with `removeAll(keepingCapacity:)`. "After warm-up, frames of q3dm1 with a dynamic light keep their lists' storage and leave the heap where it was" (`WorldLifetimeTests`), serially and in parallel, checks that the three lists keep their buffers' addresses over 400 frames and that the heap's quietest round of 50 frames grows by less than 8 KB |
| A10.2 | Pass | A map change is `RE_Shutdown`, then a new registration: `release()` waits for the GPU, lets the texture cache go (lightmap atlas pages included) and drops the world. "A map change lets go of the old world's lightmaps and draws the new one" holds a weak reference to q3dm1's atlas page, sees it freed, then loads and draws q3dm17 |
| A10.3 | Pass | Review and the compiler: everything the front end hands over is `Sendable` (`DrawSurface`, `SortKey`, `RenderedView`, `PlannedView`, `EntityLight`, `CulledRange`, `ResolvedDraw`, `PassLayout`), and the parallel stages take `@Sendable` closures in Swift 6's strict concurrency |
| A10.4 | Pass | Leaf marking, culling and light-grid sampling each map fixed, disjoint ranges to their own results (`ParallelStage.mapNow`), which the calling thread merges in range order; nothing a task reads is written while the tasks run. The split render pass makes its encoders and ends them on the calling thread in order, and commits the frame's command buffer, the lanes and the tail as one ordered array. T10.7 and "Four of q3dm1's named views draw the same pixels with `com_parallel` 0 and 1" show identical draw lists and identical pixels |

## Faults planted

Each fault was put in alone, the test named was run, and the file was put back.

| Fault | Caught by |
| --- | --- |
| The atlas's clamp to a lightmap's texel centres left out (`Material.metal`) | "Coordinates past a lightmap's edge stay on its edge texel": three of four cases. q3dm1's comparison of atlas and own textures did not catch it, because no surface there reaches a lightmap's edge, which is why the direct test exists |
| The frame's autorelease pool left out (`MetalSceneRenderer+Drawing.swift`) | The heap test: every round grew, by 0.5 KB a frame serially and 1.5 KB in parallel (this was F-1 itself) |
| The culling tasks holding a copy of the front end (`ViewFrontEnd+Culling.swift`) | The heap test's storage check: the ring of draw surfaces moved every frame (this was F-2 itself) |

## Tests

`Scripts/parity.sh` reproduces all 50 pinned captures, and writes the views of q3dm1 for T10.5.

| Id | Result | Evidence |
| --- | --- | --- |
| T10.1 | Pass | `WorldTraceTests`: `assets-world.txt`'s patches after stitching and tessellated from near and far, vertices and indexes equal to id's |
| T10.2 | Pass | `RetailWorldTests`: `retail-world.tsv`, 50 views on each of q3dm1, q3dm6 and q3dm17: clusters, far planes, visible leaves and sorted lists equal to id's |
| T10.3 | Pass | `WorldTraceTests`: 60 views of `render.py`'s map with entities, sprites, lights, polygons and area masks, and one past the 32-light and 1,023-entity limits: the sorted draw surfaces equal id's, and `SortKey` orders as the packed integer |
| T10.4 | Pass | `WorldTraceTests` (200 samples) and `RetailWorldTests` (1,000 seeded points on each map): light-grid samples equal to id's |
| T10.5 | Pass | `WorldViewProbeTests`: q3dm1 from seven named viewpoints against the comparison reference's screenshots, sky cleared to black: mean absolute error 0.14/255 to 0.24/255, and 99.84% to 100% of pixels within 8/255 (the tolerance is 2/255 and 99%) |
| T10.6 | Pass | `FinalPassTests`: every third level of six gamma and overbright settings within 1/255 of id's `R_SetColorMappings` ramp |
| T10.7 | Pass | `WorldTraceTests` and `RetailWorldTests` run with `com_parallel` 0 and 1: visible sets and draw lists identical, and equal to id's |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md); this phase adds 11 rows and changes one, adds 3 for the id
capture program and 1 for the comparison reference.

## Known limits

- Models (MD3), skins, marks, fog's colours, flares and portals are Phase 11's. `r_speeds` prints 0 for their
  counters and for overdraw.
- Patches are tessellated on the CPU into each frame's buffers, as id did at draw time: their level of detail
  depends on the view, so nothing is kept between frames. Flat faces and triangle soups go the same way.
- T10.5 needs the comparison reference's client (a window, CMake, Homebrew's SDL2 and the owner's CD key file).
  Without its capture the test is skipped, so the gate runs `parity.sh` before `verify.sh`.

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | A10.1 | Metal autoreleases encoders and descriptors, and no pool drained on the game's thread: every frame kept about 0.5 KB, 1.5 KB with the split pass | `endFrame` drains its own autorelease pool |
| F-2 | A10.1 | The parallel culling tasks read a copy of the whole front end that was still alive while the survivors were added, so the first new draw surface of every view copied the 65,536-entry ring | The tasks borrow the front end from a method that doesn't mutate it (`culledRanges`) |
| F-3 | S10 | Two comments in `WorldViewProbeTests` named ioquake3 | They name the comparison reference |
| F-4 | S2 | Line lengths, parameter order in four comments, missing `- Returns:` on seven helpers, and summaries ending in a code possessive | `swift format`, and the comments completed or reworded |
| F-5 | S6 | `TextureCache.swift` reached 304 lines with the atlas | The atlas's helpers moved to `TextureCache+Atlas.swift` |
