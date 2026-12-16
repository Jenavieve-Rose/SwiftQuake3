<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 12 audit: Audio on PHASE

Run on 15 December 2026 against the working tree that becomes the commit `Phase 12: Audio on PHASE`, on `main`
after `Phase 11: Renderer III: models and effects` (`ff13c9a`). Checklist: design doc 7.4 (S1–S10) and Phase 12's
own items (A12.1–A12.4).

Tools: macOS 27.3, Xcode 27.3, and the `swift` on the path is 6.4.3.

## Result

`Scripts/verify.sh` passes every step: 514 tests, 507 pass, 4 wait for later phases (ledger L-2 to L-4) and 3 run only in its release step, which passes. The tests pass again under Thread Sanitizer and through the Xcode scheme. The one warning printed is SwiftPM's "missing creator for mutated node" for the renderer's `.metal` bundle, a toolchain bug `verify.sh` has ignored since Phase 9. The first run stopped because the Xcode scheme lacked `Quake3AudioTests`; `xcodegen generate` fixed it.

`Scripts/parity.sh` passes: all 57 pinned captures reproduce, among them this phase's `retail-director.txt` and `director-script.txt`. It also builds the OpenAL client and writes a fresh `captures/openal.txt`, which T12.9 then compares. This run settles Phase 11's standard audit (S11), which waited for it.

`Quake3Audio` is new: 27 files, about 3,700 lines of Swift. It holds id's sound rules and PHASE's playback:

- `Registry/SoundRegistry` registers and decodes sounds.
- `Director/` holds `snd_dma.c`'s channel rules: `SoundDirector`, `MixerClock` (the Mac's DMA), music
  (`BackgroundTrack`) and streamed samples (`RawSampleBuffer`).
- `Output/DirectedSoundSystem` is the client's `SoundSystem`. It hands an `AudioFrame` to an `AudioOutput` each
  update.
- The `PHASEAudioOutput` files are the only PHASE code. They cover sounds, loops with Doppler, streams, reverb,
  occlusion by the map's walls (`Occlusion/OccluderGeometry`), the console's controls and the read-back T12.9
  compares.

The comparison reference gains a second ioquake3 client built with OpenAL, and the `sq3_openal` capture.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | Debug and Release builds from nothing without a warning in `verify.sh` |
| S2 | Pass | `swift format lint --strict` prints nothing |
| S3 | Pass | No force unwrap, `try!`, `as!`, `fatalError` or `@unchecked Sendable` in `Quake3Audio` or its tests. The only `unsafe` is in `PHASEAudioOutput+Streams.swift`, where an `AVAudioPCMBuffer`'s channels are written |
| S4 | Pass | Review against 5.3: `SoundHandle`, `SoundPlacement`, `AudioCommand`, `RawStream`, `SpatialMode`, `ReverbPreset`, `WorldChange` and `PlacedSource.Owner` replace id's integers. id's channel numbers stay numbers where the game passes them |
| S5 | Pass | Review. Calls read as `director.startSound(_:at:entity:channel:milliseconds:registry:)`, `output.load(_:)`, `output.placedSources()`, `DopplerShift.openALRate(source:velocity:listener:)` |
| S6 | Pass, after F-2 and F-3 | Every file in `Quake3Audio` and its tests is under 300 lines, and every function under 40 |
| S7 | Pass | Music and streamed samples check every slice against the file's length (`BackgroundTrack.chunkLength(named:)`, `RawSampleBuffer.sample`). An unusual music format is refused with a warning where id would loop forever. Sound files are Phase 3's decoders |
| S8 | Pass | Every chunk has its test (T12.1–T12.9). Malformed music and stream input are covered by `MusicTests`, the director's overreads and drops by `director-script.txt`. The deferred-test ledger is unchanged |
| S9 | Pass | New files start with the SPDX line. `retail-director.txt` and `director-script.txt` hold calls and numbers only; the OpenAL capture stays in the git-ignored `Reference/captures` |
| S10 | Pass | `Scripts/check-imports.sh` passes with `PHASE`, `AVFAudio` and `ModelIO` added to the allow-list. Nothing is copied from `ioq3-main`. Behaviour comments cite id's files; ioquake3 is named only where D-12 makes it the spatial reference, and in the comparison's own code |

## Phase 12 items

| Id | Result | Evidence |
| --- | --- | --- |
| A12.1 | Pass | `import PHASE` and every PHASE type name appear only in the nine `Output/PHASEAudioOutput*.swift` files |
| A12.2 | Pass, after F-1 | Sounds are given to PHASE when they are registered, through `AudioOutput.load(_:)`, and when an output starts, never from a frame; `AudioFrame` no longer carries sounds. In T12.9's replay of `four.dm_68` the frame after the map's 446 registrations took 415 ms before the fix; afterwards no update takes more than 4 ms in a debug build |
| A12.3 | Pass, after F-4 | `PHASESmokeTests` "Shutdown releases every asset…" runs sounds, loops, music and the walls, then asks PHASE itself: no asset left in its registry, no object in its scene, the engine stopped. Five runs in a row pass |
| A12.4 | Pass | ioquake3's values are six named constants that say where they come from: `SpatialMode.openALReferenceDistance`, `openALRolloff`, `openALMaximumDistance`, `openALGraceDistance` and `DopplerShift.openALDopplerFactor`, `openALSpeedOfSound`. The fade and Doppler are OpenAL's published formulas. No OpenAL is linked; its third-person threshold is not taken (`DIFFERENCES.md`) |

## Faults planted

| Fault | Caught by |
| --- | --- |
| OpenAL rolloff 2 → 1.9 | T12.9: the gains of the recording's placed sources |
| A sound the listener's entity makes at a point played at the listener in spatial mode (id's rule) | `OpenALPlacementTests` "A sound the listener's entity makes at a point…"; the recording never has one, so T12.9 alone passes |
| Welding distance of the walls' corners 0.1 → 20 | T12.7: 466 issues |

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T12.1 | Pass | `SoundRegistryTests`: the hit sound first, names kept whatever their case; missing, damaged, stereo and player sounds keep a number and play the default ramp; 8-bit sounds widened; too long a name, an empty name and sound 4,097 as id handles them |
| T12.2 | Pass | `DirectorTraceTests`: `retail-director.txt` (`four.dm_68`) and `director-script.txt`, call for call against id's own `snd_dma.c` |
| T12.3 | Pass | `DistanceCurveTests`: from 0 to 2,000 units, classic mode equals id's line and spatial mode the OpenAL curve as ioquake3 set it, within 0.001 |
| T12.4 | Pass | `LoopTests`: loops start, carry on and restart for a new sound across frames; cleared, real and muted loops; real loops at 90/127; OpenAL's Doppler shift; loops placed and stopped on PHASE |
| T12.5 | Pass | `MusicTests`: the introduction runs into its loop with no gap, every sample in order; streamed samples resampled as id stepped through them, in order; id's warnings; PHASE's push streams |
| T12.6 | Pass | `PHASESmokeTests`: a placed and a local sound start, play and stop on the Mac's output, in both modes. `SoundControlsTests` adds the console's variables and commands |
| T12.7 | Pass | `OccluderTests`: the walls of a two-room map and of `q3dm1` (840 walls, 10,132 triangles) are closed and bounded |
| T12.8 | Pass | `ReverbTests`: reverb and occlusion controls; local sounds and music stay dry |
| T12.9 | Pass | `OpenALPlacementTests`: 750 frames of `four.dm_68`. 44,015 of the 45,009 sources ioquake3 was playing are also playing in the port, and every one has the same relative flag, position, velocity and gain. All 266 new sources are there but the 24 the director refuses under id's limits |

Where the port departs from id's code on purpose, and where it departs from the OpenAL reference, is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md). This phase adds 37 rows.

## Known limits

- T12.9's capture is not repeatable as a whole: OpenAL frees sources on the audio device's clock while a timedemo
  runs as fast as the Mac draws. So it is never pinned, and it compares only the sources both sides have in a
  frame, with every new one required.
- Classic mode pans by speaker through PHASE's channel-based spatialisation, not id's exact left and right volumes
  (`DIFFERENCES.md`).
- Nothing in the app plays sound yet: the client takes its sound system from whoever makes it, and the app gets a
  client at Phase 13. Until then `q3tool listen --data <folder> <demo>` plays a demo's sound through
  `DirectedSoundSystem` and PHASE in real time, for a person to hear; options set `s_spatialMode`, `s_reverbLevel`
  and the rest.

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | A12.2 | The first frame after a map's registrations loaded every sound into PHASE: 415 ms in a debug build | Sounds load at registration and at start through `AudioOutput.load(_:)`; frames carry none |
| F-2 | S6 | `DirectedSoundSystem.swift` reached 393 lines | Registration, output and walls moved to `+Registration`, music and streamed samples to `+Music` |
| F-3 | S6 | `SoundDirector.startSound` was 62 lines, and four test helpers over 40 | `isLimited(_:entity:milliseconds:)` and `fill(_:with:at:entity:channel:isReplacing:)` split out; the replays' dispatchers and the two-room builder split the same way |
| F-4 | A12.3 | After `shutdown()` PHASE still held the sounds' and streams' assets: it releases an asset only once the events that used it are gone, at a later update | `shutdown()` repeats the unregistrations after each engine update until PHASE holds none, for half a second at most |
| F-5 | T12.9 | A sound the listener's entity made at a fixed point played at the listener, where ioquake3 places it | `SoundPlacement.listenerFixed`: placed in spatial mode, at the listener in classic mode |
