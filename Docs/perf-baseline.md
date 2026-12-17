# Performance baseline, 17 December 2026

Commit `0ae2d9d`, Release app, MacBook Pro (M4 Pro, 10 performance and 4 efficiency cores), 2560 × 1440 at 120 Hz,
full screen, native modules, `r_swapInterval 0`, `com_maxfps 0`, `r_smp 1`.

Benchmark: `SwiftQuake3 +timedemo 1 +demo four` (`four.dm_68`, pak8).

## Frame rate

| Run | Frames | Seconds | fps |
| --- | --- | --- | --- |
| 1 | 1,252 | 4.2 | 296.1 |
| 2 | 1,255 | 4.0 | 313.9 |
| 3 | 1,253 | 4.2 | 298.6 |
| 4 | 1,252 | 4.2 | 299.4 |

About **300 fps, 3.3 ms a frame**.

These runs are not what the numbers say. A copy started from a shell stays behind the front app, which the owner
found: it went to full screen only once clicked, and its first frames (and in some runs the demo) were drawn in a
window. They are kept as measured.

## Where the CPU goes (Time Profiler, the 3.55 s of demo frames)

One sample is a millisecond of one thread. The game thread (`GameHost.run`) is busy 2,618 ms of 3,550: it is the
limit.

| Work | CPU ms a second | Thread |
| --- | --- | --- |
| `RecordingRenderer` stand-in inside `MetalSceneRenderer` (writes every `addPolygons`/`addEntity` as hex text, then throws it away) | 399 | game |
| PHASE `engine.update()` once a game frame | 353 | audio actor |
| cgame `drawFrame`, the rest | 119 | game |
| Rest of the host frame | 91 | game |
| `FramePlanner` (tessellation and plan) | 82 | game |
| `FrameEncoder` | 76 | render actor |
| `ViewFrontEnd` | 35 | game |
| Demo reading and parsing | 9 | game |
| Sound director | 6 | game |

- The stand-in is 54% of the game thread's time: 1.3 ms of every 2.5 ms frame. Marks (`addMarks`) alone send it
  860 ms in the window.
- 800 samples' top frame is `malloc`, `free`, retain or release: per-frame allocation is visible.
- PHASE is updated at the frame rate, 300 times a second, so its cost grows with fps. It isn't on the game thread,
  but the queue of `play` calls is unbounded if PHASE falls behind.

## GPU (Metal System Trace)

GPU busy 28–37% while the demo plays: about 1.1 ms a frame. The GPU is not the limit.

The display trace reported **Direct to Display: No** for every surface, with no detachment reason. Under Instruments
the app may not have been the front full-screen window, so the HUD's own present-mode line is the better check.

## Other things seen

- Two launches in seven from the shell printed nothing for 40 seconds until stopped: the copy was never brought to
  the front.
- The demo's start loads the cgame three times (`CL_InitCGame` 0.8–0.95 s each, renderer initialised each time).

## After removing the stand-in, and launching straight to full screen

Same machine and settings. Two changes:

- The Metal renderer no longer feeds Phase 9's `RecordingRenderer` stand-in. It answers entity tokens and the
  potentially visible set itself (`WorldQueryTests` proves both equal the stand-in's on three retail maps).
- The app holds the engine's frames from launch until the window is in full screen, so a full-screen game draws
  its first frame there, and it enters full screen only once the app is in front. A copy started from a shell is
  brought forward by Launch Services (`open` on the bundle); macOS lets no app take the focus for itself.

Removing the stand-in alone, with the old launch: 318.8, 305.0, 305.2, 307.7 fps.

With both, the copy brought forward by `open` and killed as soon as it printed its result:

| Run | Frames | Seconds | fps |
| --- | --- | --- | --- |
| 1 | 1,260 | 2.9 | 439.0 |
| 2 | 1,260 | 2.8 | 450.2 |
| 3 | 1,260 | 2.8 | 449.4 |
| 4 | 1,260 | 2.8 | 452.7 |

About **450 fps, 2.2 ms a frame**, half as fast again. The demo now counts 1,260 frames every run, against
1,252 to 1,255 before.

Metal System Trace still lists **Direct to Display: No** for every display surface, but with no surface size,
format or reason. The display swapped up to 437 times a second, the game's own rate, which a 120 Hz composited
display would not. The Metal HUD settles it: the owner played a fresh Release build, launched with `open`, which
went straight to full screen, and the HUD said **Direct**, at 400 to 500 fps with steady frame times.

## At the best-quality defaults (doc D-20)

The same timedemo of `four` (1,260 frames), in front and full screen, with the app's new defaults: `r_picmip 0`,
`GL_LINEAR_MIPMAP_LINEAR`, 16× anisotropic filtering and 4× multisampling.

| Run | fps |
| --- | --- |
| 1 | 402.2 |
| 2 | 407.1 |
| 3 | 405.4 |
| 4 | 405.0 |

About 405 fps, or 2.5 ms a frame, against about 450 at id's settings: the best quality costs about a tenth. The
first launches straight after a fresh build twice printed nothing within a minute; every run after them finished
in 7 or 8 seconds.

## With memoryless multisampling (`0e9ab02`)

The same timedemo and defaults, after the multisampled colour and the depth moved into tile memory only: each pass
copies the latest frame into its samples and resolves into the other of two frame textures, so the 4× samples are
never written to memory or read back.

| Run | fps |
| --- | --- |
| 1 | 607.5 |
| 2 | 605.2 |
| 3 | 608.1 |
| 4 | 608.4 |

About 607 fps, or 1.65 ms a frame: half as fast again as before (about 405), and faster than id's own settings
were with the samples in memory (about 450). Every run finished in about 2 seconds of demo.

## With volumetric fog (Phase 14F, doc D-21)

The same timedemo and defaults, with the app's new `r_fog 2`, before the phase's commit. The same build with
`+set r_fog 0` (id's fog), and a Release build of `3887fad` (the commit that measured about 607), were run the
same afternoon, one after the other, killed as soon as each printed its result.

| Run | `r_fog 2` | `r_fog 0` | `3887fad` |
| --- | --- | --- | --- |
| 1 | 403.5 | 423.4 | 410.3 |
| 2 | 408.6 | 185.6 | 425.7 |
| 3 | 416.5 | 368.5 | 416.0 |
| 4 | 421.7 | 422.3 | 425.7 |
| Check | | 428.3 | |

All three land at about 410 to 425 fps (2.4 ms a frame); the 185.6 and 368.5 runs are outliers. The older build
gives the same as the new one, so the drop from about 607 is the machine on that day (on mains, high power mode,
idle), not Phase 14F's code. The game thread is the limit (see above), so the volume's compute passes and shadow
maps cost nothing measurable here; a fogged map in front of the camera is the owner's hand check.

## With model shadow maps (Phase 14F, doc D-22)

The same timedemo with the app's new `cg_shadows 4` (and `r_fog 2`), then with `+set cg_shadows 2` (id's stencil
shadows), the same build, one run after another, each killed as soon as it printed its result.

| Run | `cg_shadows 4` | `cg_shadows 2` |
| --- | --- | --- |
| 1 | 395.7 | 408.6 |
| 2 | 400.9 | 414.1 |
| 3 | 398.5 | 415.7 |
| 4 | 397.1 | |

Shadow maps cost about 4 per cent here (about 398 against 413 fps, 0.09 ms a frame): `four` has three other
players in view, each a group drawn twice into its map plus a pass over the floor under it.

## With repaired stencil shadows (Phase 14F, doc D-23)

The same timedemo with `+set cg_shadows 5` (closed volumes counted where hidden, each ending at the floor under
its model) and `cg_shadows 4` taken in turn, the same build, each copy in front and full screen, killed as soon as
it printed its result and gone before the next started.

| Run | `cg_shadows 5` | `cg_shadows 4` |
| --- | --- | --- |
| 1 | 407.1 | 405.3 |
| 2 | 416.3 | 407.5 |
| 3 | 412.4 | 408.6 |

The repaired volumes cost no more than the shadow maps here (about 412 against 407 fps, within the runs' spread).
