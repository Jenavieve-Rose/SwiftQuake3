<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 11 audit: Renderer III, models and effects

Run on 15 December 2026 against the working tree that becomes the commit `Phase 11: Renderer III: models and
effects`, on `main` after `Phase 10: Renderer II: the world` (`74b6417`). Checklist: design doc 7.4 (S1–S10) and
Phase 11's own items (A11.1–A11.3).

Tools: macOS 27.3, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

**Closed by the owner without a full `verify.sh` run.** The owner asked to commit and move on to Phase 12 while
`verify.sh` was running its tests. Before it was stopped, it had passed lint, the import check, the test-target
check, project freshness, the bytecode translation and the Debug build. The Release build, the whole test run,
Thread Sanitizer and the release-only retail steps did not run, and `parity.sh` was not run. S11 therefore stays
unticked; the next gate's `verify.sh` and `parity.sh` runs cover this phase too.

What did run: every chunk's tests in `Quake3MetalRendererTests` under `MTL_DEBUG_LAYER=1 MTL_SHADER_VALIDATION=1`
(104 tests in 41 suites passed together before the video stages; every later addition passed alone and with its
neighbours), and `swift format lint --strict` on the whole package.

`Quake3MetalRenderer` is now 130 files, about 18,700 lines of Swift, MSL and shared headers. Phase 11 adds MD3
models and skins (`tr_model.c`, `tr_mesh.c`, `tr_skin.c`), effect surfaces (`tr_surface.c`), vertex deforms as a GPU
compute stage with a bit-exact Swift reference (D-19), the sky (`tr_sky.c`), fog (`tr_shade.c`,
`tr_shade_calc.c`), mirrors and portals (`tr_main.c`), mark fragments (`tr_marks.c`), flares tested on the GPU and
used a frame late (D-17, `tr_flares.c`), volume and planar shadows on an 8-bit stencil (D-18, `tr_shadows.c`), video
stages' hooks and the debug views.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Partial | Debug build without a warning in `verify.sh`; the Release build was not reached |
| S2 | Pass | `swift format lint --strict` prints nothing |
| S3 | Pass | No force unwrap, `try!`, `as!` or `fatalError` in the renderer; the one `@unchecked Sendable` is still `LanePieces` (Phase 10). `unsafe` expressions are in 13 files, where Metal hands over raw memory |
| S4 | Pass | Review against 5.3: `StencilUse`, `DrawPrimitive`, `FlareKey`, typed handles; no packed C flags outside the GPU mirrors |
| S5 | Pass | Review. Calls read as `planner.addShadowVolume(placement:)`, `flares.test(scene:isPortal:time:fade:results:)`, `renderer.flareResults(count:encoder:)` |
| S6 | Pass, after F-1 | Every source and test file is under 300 lines but `FramePlanner.swift`'s split, now 270 |
| S7 | Pass | Damaged models are refused with the file and offset (Phase 3's reader); limits (`MAX_FLARES`, shadow edges, portal depth, mark fragments) behave as id's, departing only as `DIFFERENCES.md` lists |
| S8 | Partial | Every chunk has a test against id's own code or the comparison reference; run per suite, not by `verify.sh` |
| S9 | Pass | New files start with the SPDX line; fixtures hold synthetic data, sizes or checksums; probe images stay in the git-ignored `Reference/captures` |
| S10 | Pass | `Scripts/check-imports.sh` passed in `verify.sh`; no comment names ioquake3 |

## Phase 11 items

| Id | Result | Evidence |
| --- | --- | --- |
| A11.1 | Pass | A view drawn through a portal refuses another portal with id's developer warning (`ViewFrontEnd+Portals.swift`); "A portal view that sees a portal refuses to draw another, with a developer warning (A11.1)" and the mirror test, which draws one reflected view and none of its own |
| A11.2 | Pass | Unsupported input is reported by name where id reports it, and once, since a material is made once: unknown keywords, deforms and `tcMod`s when parsed, a stage without an image when the material is finished (all byte-exact in `assets-shaders.txt`, T9.3). The draw path's packing `switch`es are exhaustive with no `default`, and what can't be drawn (a `noise` wave where a table is needed, too many `tcMod`s) stops with id's `ERR_DROP` naming the shader |
| A11.3 | Pass | `shaderLayouts` (`Layouts.metal`) checks size, alignment and every field offset of all ten structures in `ShaderTypes.h`, `DeformStep` and `DeformProgram` included, against their Swift mirrors |

## Faults planted

| Fault | Caught by |
| --- | --- |
| Shadow volume passes swapped (increment on back faces) | `EffectProbeTests`'s shadow probe and `ShadowTests` |
| Flare fade 2,000 → 1,000 ms | `FlareTraceTests`: 237 rows |
| Flare window rounding 0.5 → 0.4 | `FlareTraceTests`: 150 rows |
| Flare quad size 8 → 9 | `FlareTraceTests`: 46 rows |
| Flare capacity + 1 | `FlareTraceTests`: 9 rows |
| Flare depth test at 0.99999 | `FlareTests`: two expectations |

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T11.1 | Pass | `WorldTraceTests` and `RetailWorldTests`: `assets-meshes.c`'s registrations, tags, bounds and lerped points, and retail player, weapon and item models, equal to id's |
| T11.2 | Pass | `RetailWorldTests`: 500 seeded impacts' mark fragments equal to id's `tr_marks.c` |
| T11.3 | Pass | `SkyTraceTests`: sky clipping, box strips and cloud points and coordinates bit for bit |
| T11.4 | Pass | `FogTraceTests` bit for bit; `FogKernelTests` within 1e-4 and 1/255 |
| T11.5 | Pass | `EffectProbeTests`: sky, fog, mirror, portal, rail and shadow probes within the 7.2 tolerance |
| T11.6 | Pass | `DemoValidationTests`: `four.dm_68` plays to its end, flares and volume shadows on, under API and shader validation, with no message |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md); this phase adds 23 rows and changes one.

## Known limits

- Video stages show their scratch texture until the client's film decoder (chunk 13.5).
- In 1.32b `RB_SurfaceFlare` is compiled empty and `r_flares` defaults to 0, so map flares never drew; the port
  draws them only with `r_flares 1`.
- The comparison reference's flares are not id's, so flares are proven by id's `tr_flares.c` trace, not a probe.

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S6 | `FramePlanner.swift` reached 307 lines | `RB_StretchPic` moved to `FramePlanner+Pictures.swift` |
