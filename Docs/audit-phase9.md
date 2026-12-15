<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 9 audit: renderer foundation

Run on 15 December 2026 against the working tree that becomes the commit `Phase 9: renderer foundation`, built in
the worktree `SwiftQuake3-phase9` (branch `phase9-renderer`) and rebased onto `Phase 8: client and demos`
(`97f41d9`). Checklist: design doc 7.4 (S1–S10) and Phase 9's own items (A9.1–A9.4).

Tools: macOS 27.2.1, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

**Clean, after five fixes.** `Scripts/verify.sh` passes every step, with Metal API and shader validation on for the tests and once more under Thread Sanitizer. Of the 432 package tests, 425 pass; seven are skipped: four deferred (ledger L-2 to L-4, none new to the code) and three that run only in `verify.sh`'s release step, where they pass. The retail tests ran against the owner's data, and T9.6 ran against a capture `parity.sh` had just made.

`Quake3MetalRenderer` is 64 files, about 8,700 lines of Swift, MSL and one shared header. It ports id's texture
upload (`tr_image.c`), material building (`tr_shader.c`), stage maths (`tr_shade_calc.c`, on the GPU) and the
command list with 2D, films, fonts and screenshots (`tr_cmds.c`, `tr_backend.c`, `tr_font.c`, `tr_init.c`), and
gives the client a `SceneRenderer` on Metal 4 (`MetalSceneRenderer`). The world, models and the scene are later
phases': until then those calls are answered as the recording renderer answers them.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 without a build warning, Debug and Release, arm64 only. SwiftPM's debug build prints "missing creator for mutated node" for a bundle with a `.metal` file, a toolchain bug that `verify.sh` filters by its exact text |
| S2 | Pass | `swift format lint --strict` prints nothing |
| S3 | Pass | No force unwrap, `try!`, `as!`, `fatalError`, `@unchecked Sendable` or `nonisolated(unsafe)` in the renderer. `unsafe` expressions are in ten files, all where Metal hands over raw memory: buffer contents, the read-back copy and `CGImage` for JPEG screenshots |
| S4 | Pass | Review against 5.3. Handles are typed (`MaterialHandle`, `TextureHandle`); blends, wraps, texture modes, render commands and screenshot formats are enums; pipelines are keyed by `PipelineKey` |
| S5 | Pass | Review. Calls read as `scene.drawStretchPicture(x:y:width:height:textureCoordinates:shader:)`, `try planner.plan(commands.takeCommands())`, `try renderer.drawFrame(plan, encoder:textures:registry:)` |
| S6 | Pass | Every source and test file is under 300 lines; the longest are `TextureReplay.swift`, 273, and `FrameEncoder.swift`, 264 |
| S7 | Pass | Damaged images, scripts and films end the level with id's messages (`Draw_StretchRaw: size not a power of 2`, wrong pixel counts, client numbers out of range); a font file of the wrong size gives id's "FreeType code not available" and leaves the module's structure as it was; frame overflows are checked against id's limits (`RenderCommandList`, 1,000 vertices and 6,000 indices a batch) |
| S8 | Pass | Every chunk has a test against id's code (T9.2 to T9.5, byte for byte where the CPU computes) or against a reference screenshot (T9.6) with retail data. The ledger is current: L-5 re-runs T9.6 on the whole screen at Phase 11 |
| S9 | Pass | All 92 renderer source, shader and test files start with the SPDX line. No fixture holds retail bytes: `retail-textures.tsv` and `retail-materials.tsv` hold checksums, and the main menu's screenshot stays in the git-ignored `Reference/captures` |
| S10 | Pass, after F-5 | `Scripts/check-imports.sh` passes. Every id file a comment cites exists in `Quake-III-Arena/code`, except `assets_shaders.c`, `assets_stages.c` and `assets_textures.c`, this project's capture harness in `Reference/id`. No comment names ioquake3 |

## Phase 9 items

| Id | Result | Evidence |
| --- | --- | --- |
| A9.1 | Pass | A search for `import Metal`, `MetalKit`, `MetalFX` and `QuartzCore` outside `Engine/Sources/Quake3MetalRenderer` finds nothing in the engine, the app or their tests, apart from the renderer's own test target |
| A9.2 | Pass, after F-2 | `MetalSceneRenderer.release()` (shutdown, and a new registration) waits for the renderer to go idle, then lets every texture go, films' included, and empties the registries and fonts. "Shutdown lets every texture go" checks that the cache is empty and that the next registration draws again. Pipelines, depth states, samplers and the frame buffers are made once and kept across restarts, as the device is |
| A9.3 | Pass | The CPU waits on the GPU in four places: a frame slot still in use when three frames are in flight (`waitForSlot`, counted in `statistics.slotWaits`), the frame that takes a screenshot, the end of a registration that copied textures, and teardown. A normal frame waits for none of them |
| A9.4 | Pass, after F-3 | Every shader is in `Shaders/*.metal` (five files, with `ShaderTypes.h` and `StageMaths.h`), loaded with `makeDefaultLibrary(bundle: .module)`. Pipelines are compiled at setup or when a registration finds a new `PipelineKey`; buffers are made at setup. In a frame only two things can make a resource, both as id did at the same moment: a registration the module makes mid-frame (id loaded images there too), and a film whose frame size changes (id re-specified `*scratch` with `qglTexImage2D`). `verify.sh` and the Xcode scheme now run every test with `MTL_DEBUG_LAYER=1` and `MTL_SHADER_VALIDATION=1`, and the run is clean |

## Faults planted

Each fault was put in alone, the test named was run, and the file was put back.

| Fault | Caught by |
| --- | --- |
| The 2D colour's red scaled to 230/255 (`FramePlanner`) | T9.6: 94.0% of pixels within 8/255, below 99% |
| Front faces counter-clockwise; depth not remapped to Metal's 0…1 | T9.1 |

Two mutations tried for T9.6 change nothing, as id's renderer would not: `r_overBrightBits` doesn't touch 2D (2D
stages are vertex-coloured or `rgbGen identity`), and `r_textureMode` doesn't touch images without mipmaps, which
`Upload32` always filters linearly. A UI time half a pulse late stays within the tolerance, because the pulse is a
faint glow on one word.

## Tests

`Scripts/parity.sh` reproduces all 48 pinned captures, and writes the main menu's screenshot for T9.6.

| Id | Result | Evidence |
| --- | --- | --- |
| T9.1 | Pass | `CalibrationTests`: every pixel of the numbered objects against hand-placed expectations |
| T9.2 | Pass | `assets-textures.txt` and `retail-textures.tsv` (all 1,919 retail images, two passes): byte for byte |
| T9.3 | Pass | `assets-shaders.txt` and `retail-materials.tsv`: byte for byte; all 876 pipeline keys compile under validation and draw OpenGL's results |
| T9.4 | Pass | `assets-stages.txt`: `StageMaths` bit for bit; the GPU kernel within 3.6e-7 |
| T9.5 | Pass | `shaderLayouts`: every Swift mirror's size, alignment and offsets equal the shader's |
| T9.6 | Pass | `MainMenuProbeTests`: the retail main menu, drawn by `ui.qvm`, against the comparison reference's screenshot at the same UI time, outside the banner's 640 × 120 rectangle: MAE 0.09/255 and 99.98% of pixels within 8/255. The whole screen waits for Phase 11 (L-5) |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md); this phase adds 19 rows, and 5 for the capture harness.

## Known limits

- The world, models, skins, the scene, marks and the display's gamma ramp are later chunks (10.1 to 11.7). Their calls
  are answered by the recording renderer, which draws nothing.
- T9.6 needs the comparison reference's client, which needs a window, CMake, Homebrew's SDL2 and the owner's CD key
  file. Without the capture the test is skipped, so the gate runs `parity.sh` before `verify.sh`.
- Renderer notices (`takeNotices()`) are not yet printed on the console: the client gains that with the host's
  window in Phase 12.

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S7 | The `SceneRenderer` calls couldn't report id's errors (`ri.Error`), so a damaged film frame or a stereo request would have been lost | The renderer keeps the error (`takeError()`); the client raises it at the end of the frame and of the registration. `registerFont` returns `nil` for a missing font, and the client then leaves the module's memory alone, as id did |
| F-2 | A9.2 | `TextureCache.removeAll` waited only for its own copies, not for frames still reading the textures | `MetalSceneRenderer.release()` waits for the renderer to go idle first; `removeAll`'s comment says so |
| F-3 | A9.4 | `verify.sh` ran the tests without Metal's validation layers | `verify.sh` and the scheme set `MTL_DEBUG_LAYER` and `MTL_SHADER_VALIDATION` |
| F-4 | S2 | Line lengths, import order and five comment summaries that ended in a possessive after a symbol | `swift format`, and the summaries reworded |
| F-5 | S10 | Two comments in `MainMenuProbeTests` named ioquake3 | They name the comparison reference and `Reference/screen.py` |
