<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# SwiftQuake3

A ground-up Swift 6.4 port of id Software's *Quake III Arena* 1.32b engine for Apple Silicon Macs, using
only Apple frameworks: Metal 4 for graphics, PHASE for audio, Network.framework for multiplayer.

**Status:** Phase 1 (core runtime: console, commands, variables, keys, clock). Nothing is playable yet.

The plan, the engineering standards and the phase-by-phase checklist live in the design document:
<https://claude.ai/artifact/3FQ68D4HCpVxwVGZbncsNC> (snapshot: [`Docs/DesignDoc.html`](Docs/DesignDoc.html)).

## Build and test

Requirements: macOS 27, Xcode 27 (Swift 6.4), [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
Scripts/verify.sh                      # lint, import check, Debug + Release builds, every test, Thread Sanitizer
swift test --package-path Engine       # engine tests only
xcodegen generate                      # regenerate SwiftQuake3.xcodeproj from project.yml
Scripts/parity.sh                      # build the comparison references (id's C files, ioquake3) and check their traces
```

`Scripts/parity.sh` also needs `cmake` and an installed SDL2; see [`Reference/README.md`](Reference/README.md).
ioquake3 is used for comparison only: none of its code is part of the port.

Tests that need game data look for a `baseq3` folder holding `pak0.pk3` … `pak8.pk3` in `Game3/` or
`Game Files/` above this folder, or wherever `SWIFTQUAKE3_DATA` points. Without it they are skipped.

## Game data

SwiftQuake3 ships no game data. You need your own copy of *Quake III Arena*. The game rules, HUD and menus
run from the bytecode inside your own `pk3` files, unmodified.

## Licence

GPL-2.0-or-later, as the original source. See [`COPYING`](COPYING) and [`NOTICE`](NOTICE).
