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

## Frame-time study and the drawable fix (17 December 2026)

Commit `4fb5502`, Release app, the same machine, with the owner's settings: `r_fog 2`, `r_fogShadowLights 8`,
`cg_shadows 5`, `r_ext_multisample 4`, `com_parallel 1`, `r_smp 1`, `r_swapInterval 0` (the timedemo ignores
`com_maxfps`). Each copy was started with `open -n`, brought to the front, and quit by `nextdemo quit`. Frame
times come from temporary signposts around the host frame, the wait for the back end, the back end's draw and
`nextDrawable()` (never committed), recorded with Time Profiler and Metal Application over the whole demo.

### The game thread was not the limit

Per frame of the unchanged build (2.59 ms under tracing):

| Measure | Mean | p99 | Share of the demo |
| --- | --- | --- | --- |
| Host waiting for the back end (`syncBackEnd`) | 1.15 ms | 5.15 ms | 45% |
| Back end blocked in `nextDrawable()` | 1.24 ms | 5.17 ms | 48% |
| Server frame, through its actor | 0.01 ms | | 0.5% |

The host's own work was about 1.44 ms of each frame; the rest it spent waiting for the render actor, which was
waiting for a drawable. The GPU was busy 40–48% (about 1.1 ms a frame), and no pipeline was compiled during play.
Spikes came from the same wait: frame start to start p99 6.46 ms, **1% low 148 fps**.

The cause was the order of the back end's work. It encoded the frame, then blocked in `nextDrawable()` before
committing anything, then committed the scene and the screen pass together behind the queue's `waitForDrawable`.
The scene's GPU work could not start until a drawable came back from the display, and each drawable was held
through all of it.

### The fix

`MetalRenderer.drawFrame` now commits the scene's command buffers (the frame's own and any encoding lanes'), then
asks for the drawable, then records the screen pass alone in a new `FrameEncoder.presentation` command buffer and
commits it with the drawable's wait, signal and present. The screen pass starts with a queue barrier, so it still
waits for the scene on the GPU. Pixels are unchanged; nothing departs from id.

Alternating runs of the two Release builds, one after the other:

| Run | `4fb5502` | With the fix |
| --- | --- | --- |
| 1 | 406.8 | 454.2 |
| 2 | 409.9 | 444.4 |
| 3 | 409.6 | 454.7 |
| 4 | 406.6 | 447.4 |
| Mean | 408.2 | 450.2 |

**About 10% faster, 2.45 → 2.22 ms a frame.** Under tracing, start to start: p50 2.49 → 2.11 ms, p99 6.46 → 3.59
ms, **1% low 148 → 200 fps**. The host now waits 0.79 ms a frame for the back end (35%), still mostly for a
drawable (0.86 ms).

### Where the time goes now (Time Profiler, with the fix)

The host (client actor) is busy 65% of the demo, 1.44 ms a frame:

| Rank | Work | Share of the demo | Per frame |
| --- | --- | --- | --- |
| 1 | `FramePlanner.addClosedShadowVolume` (`cg_shadows 5`), mostly `ShadowCasters.firstHit`, `Surface.isNear` and `Set` hashing | 28.5% | 0.63 ms |
| 2 | Rest of `FramePlanner` (tessellation, batching) | 15.5% | 0.34 ms |
| 3 | `MetalSceneRenderer` scene calls (`addRefEntity` and the like) | 7.1% | 0.16 ms |
| 4 | Native cgame `drawActiveFrame` | 5.7% | 0.13 ms |
| 5 | `ViewFrontEnd` | 4.4% | 0.10 ms |
| 6 | Rest of the client, demo parsing | 2.3% | 0.05 ms |

Off the host: PHASE's `engine.update()`, once a game frame on the audio actor, uses about half a core (51%) and
grows with the frame rate; the render actor's encoding uses 16% of a core (0.35 ms a frame); `ParallelStage` work
is under 1%. `malloc`, `free` and `memmove` together take about 400 ms of the 2.8 s, spread over the planner.

GPU features, by timedemo with each turned off (before the fix): all on 402, `r_fog 0` 410, `cg_shadows 0` 430,
`r_ext_multisample 0` 448, all off 451 fps.

### Proposed next steps (not done; the owner's call)

1. Closed shadow volumes: keep each model's volume length while neither it nor its lighting origin moves, and
   find nearby casters through a grid instead of testing every surface. Up to about 0.5 ms a frame.
2. The planner's per-frame allocations: reuse its arrays and sets between frames.
3. PHASE: update at a fixed rate (the display's, or 120 Hz) instead of every game frame. Frees most of a core on
   a laptop; changes when sounds start by up to one update.
4. `com_maxfps` pacing: the host clock counts whole milliseconds, so `com_maxfps 120` gives 8 ms frames (125 fps)
   that drift against a 120 Hz display. Pace in finer units, or play with `r_swapInterval 1`. Done next (below).
5. The remaining drawable wait (0.86 ms a frame): find out when the display returns drawables at these rates,
   with the Metal HUD confirming direct-to-display.

## Pacing at `com_maxfps 120`, and the bot library's stand-in (18 December 2026)

Real play rather than the timedemo: `+set com_maxfps 120 +set r_swapInterval 0 +set g_doWarmup 0 +set
bot_minplayers 4 +map q3dm17`, the owner's settings otherwise, the copy in front and full screen, 20 s of Metal
System Trace (with temporary signposts, never committed) started 12 s after launch. The figures are the intervals
between the app's present requests over the last 8 s, when the game has settled.

Two changes:

- **Exact pacing.** id's host clock counts whole milliseconds, so `com_maxfps 120` started a frame every 8 ms (125 a
  second, which the drawable wait then held near 120 unevenly). The host's loop now starts frames exactly
  `1/com_maxfps` apart on the continuous clock (`FrameSchedule`); `HostClock` is id's, unchanged, and each frame
  still counts whole milliseconds of game time (8, 8, 9). Frame starts: p50 8.33 ms, p99 9.07–9.38 ms.
- **The bot library's stand-in.** The signposts showed one frame in twelve (every 100 ms, the bot AI's think time)
  taking 6–7 ms instead of 1–2, with or without bots. `GameBridge.withBotWorld`, which takes the library out of the
  bridge while bots use it, built a whole new `BotLibrary` to leave in its place each time (its preprocessor, movement
  and chat systems), about 4.5 ms, then freed it. `ServerBots.standIn` is now made once with the server.

| Present intervals, last 8 s | `4fb5502` | Exact pacing | Both changes |
| --- | --- | --- | --- |
| Frames a second | 122.6 | 120.0 | 120.0 |
| Standard deviation | 1.56 ms | 2.17 ms | 0.83 ms |
| p99 | 12.6 ms | 14.0 ms | 10.1 ms |
| 1% low | 77 fps | 67 fps | 98 fps |
| Intervals over 10 ms | 83 | 105 | 18 |

(Exact pacing alone looked worse here only because its run caught more of the 100 ms spikes; frame starts were
already even.) Without bots, after both changes, presents still spread more (standard deviation 1.57 ms): with
display sync off a frame is shown as soon as it is drawn, and frames take 1 to 3 ms, so where a present lands moves
with the frame's cost. Presenting at a fixed time after each frame's start would make that even, at about 2 ms more
latency: the owner's call.

## Shadow volumes, cores, PHASE and planning on the render thread (18 December 2026)

The owner's order: shadows, then more cores, then late-latching, then the tile work. Decisions (owner, 18 Dec):
planning moves to the render thread under `r_smp 1`; PHASE's update is capped at 250 a second; late-latching comes
as `r_lateLatch` (renderer 0, the app's host 1); the tile work is measured with GPU counters before any change.

- **Closed shadow volumes** (`cg_shadows 5`). The ray from each point to the floor tested every nearby caster
  triangle, and the silhouette came from a `Set` of edges. Now `ShadowCasterTree` (built with the casters at map
  load) bounds the rays, cut short by the best hit and broken in a tie to the lowest triangle, as the old scan;
  edges are sorted `UInt64` keys. `ShadowCasterTreeTests`: 4,000 seeded rays on `q3dm1` hit what the old scan hit.
  Time Profiler over the timedemo: 0.63 → 0.26 ms a frame.
- **Volumes on all cores.** Each volume is a `ClosedShadowJob`; `FramePlanner.finishClosedShadows()` builds them
  all with `ParallelStage.mapNow` at the end of the plan and fills in their draws' ranges, so the draws keep their
  place. `com_parallel` 0 and 1 draw the same frames.
- **PHASE.** All its parameter cost is `PHASEEngine.update()`, called once per client frame on `AudioActor`: about
  half a core at 450 fps, off the frame's critical path. The app's output now updates at most every 4 ms
  (`PHASEAudioOutput.cappedUpdateInterval`, a `DIFFERENCES.md` row); tests and `q3tool listen` still update every
  frame.
- **Planning on the render thread.** With `r_smp 1` the client's actor hands its `FramePlanner` and the frame's
  commands to the render thread (`UnplannedFrame`), which reads the flare results, plans, draws, and gives the
  planner back at the next sync (`PlannedFrame`); notices and errors come a frame later, as with id's render
  thread. Frames are planned on the client's actor once a material has started a film, which the client decodes.
  `PipelinedPlanningTests`: the frames are the same.

Timedemo `four` at the owner's settings (fog 2, `cg_shadows 5`, MSAA 4), alternating builds on a quiet machine:

| Build | Runs (fps) | Mean |
| --- | --- | --- |
| `4fb5502` | 395.6, 408.2, 411.4, 407.0 | 405.6 |
| All changes so far (drawable, pacing, bots, shadows, jobs, planning) | 474.9, 476.6, 475.5, 472.8 | 474.9 |

The first pair was dropped: the baseline's copy never came in front and gave no result, and the new build's run
right after it gave 282 fps. The drawable fix alone gave about 450 (above), so the shadow and planning work add
about 5%. Tests: the shadow suites, T11.6, T13.7 and the pipelined tests pass under Metal validation, and the shadow
and pacing suites under Thread Sanitizer. The six native-bot tests under Thread Sanitizer grew to 24 GB in an hour
and were stopped; the owner put them off.

### The GPU's share (Metal System Trace, timedemo `four`, all changes above, 464 fps)

| Work, per frame | GPU time |
| --- | --- |
| Main passes, fragment (the seed included) | 0.50 ms |
| Main passes, vertex | 0.25 ms |
| Stage maths and deforms (compute) | 0.21 ms |
| Screen pass (gamma, overbright) | 0.16 ms |
| **Total** | **about 1.1 ms** of a 2.15 ms frame |

The GPU is idle about half the time: the frame rate is set by the CPU (the game thread, then the render thread's
planning and encoding), not by the tile work. Folding the screen pass into the main pass would save at most about
0.15 ms of GPU time and needs the drawable earlier, which is what the drawable fix took away (+10%); skipping the
seed saves part of the 0.5 ms fragment time, also off the critical path. Neither would raise the frame rate here;
they would only lower the GPU's load (power, or a weaker GPU at a higher resolution). Left undone pending the
owner's call.

### Tile work done (owner: "do tile changes anyway")

- **The frame seed.** A build without it (an environment switch, never committed) cut the main passes' fragment time
  from 0.497 to 0.448 ms a frame and the vertex time from 0.255 to 0.235 ms: the seed costs about 0.07 ms of GPU time.
  It keeps what id's colour buffer kept where nothing is drawn, so it stays wherever that can happen. It is now left
  out of a run whose first pass begins a full-screen view that clears its colour (`r_fastsky 1`), where every sample
  is overwritten before it is read (`FrameSeed.isNeeded`, `FrameSeedTests`: the rules, and the same frames at four
  samples after any earlier frame). At the owner's `r_fastsky 0` nothing changes.
- **The screen pass** (0.16 ms) stays a pass of its own: folding it into the main pass means taking the drawable
  before the frame's work instead of after it, which the drawable fix (+10%) undid on purpose.

### Late latching (18 December 2026, owner's call)

`r_lateLatch 1`, which the app's host starts at (the renderer's default 0 is id's), turns the player's own view by
the mouse movement that came after the frame took its events, just before the frame's transforms are copied to the
GPU: `ViewLatch` (`Quake3Foundation`, counted by `HostLink`, rates from the client's `CL_MouseMove`), `LatchedView`
(planner), applied in `FrameEncoder.encode`. At most 5° either way; the latched view culls with a frustum 5° wider.
With `r_smp 1` the encode runs on the render thread after planning, so the picture takes mouse movement from about
one client frame and one plan later than the game's own angles. Frame rate is unchanged by design; the gain is
latency, which the timedemo can't show. Tests: `ViewLatchTests`, `LateLatchTests` (a latched 3° turn draws within
8/255 of the frame drawn 3° round on more than 99% of pixels, q3dm1).
