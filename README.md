<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
<p align="center">
  <img src="Docs/Images/hero.jpg" alt="SwiftQuake3: a gothic hall over lava with a glowing blue portal at its far end">
</p>

<p align="center">
  <b>macOS 27</b> · <b>Apple Silicon</b> · <b>Swift 6.4</b> · <b>Metal 4</b> · <b>PHASE</b> · <b>GPL-2.0-or-later</b>
</p>

<p align="center">
  <a href="#what-is-swiftquake3">What it is</a> ·
  <a href="#current-state">Current state</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#how-it-is-checked">How it is checked</a> ·
  <a href="#faq">FAQ</a>
</p>

# SwiftQuake3

## What is SwiftQuake3?

SwiftQuake3 is a ground-up port of id Software's *Quake III Arena* (1999), version 1.32b, to Swift for
Apple Silicon Macs. It brings none of the game: you need your own copy.

- **Faithful to the original.** id's released source decides what is right. The port is compared with that
  code's real output, step by step, down to its quirks.
- **Made for the Mac.** Metal 4 will draw, PHASE will play the sound and Network.framework will carry the
  packets. There are no third-party libraries, and no C in the app.
- **Your game, untouched.** The rules, HUD and menus will run from the bytecode in your own archives, so mods
  can work too. Your game folder is only ever read.

| 3 of 18 | 107 | 14,163 | 0 |
| :---: | :---: | :---: | :---: |
| phases closed | engine tests, all passing | lines of reference captures matched | third-party libraries |

## Current state

> [!IMPORTANT]
> **Nothing is playable yet.** The foundation, the console and the file system are done. There is no picture
> and no sound so far.

**Working today**

- The console: commands, variables, key bindings, scripts and `q3config.cfg`, with id's limits and messages.
- The frame clock, and the exact maths the physics will need.
- The file system: PK3 archives, id's search order, mods, the checks pure servers make, and saved files.

**Not yet**

- Maps, models and sounds can be read as files, but not decoded. That is Phase 3, which is next.
- Drawing, sound, the game itself, bots and multiplayer.
- Ready-made downloads: you [build it yourself](#getting-started).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/roadmap-dark.svg">
  <img src="Docs/Images/roadmap-light.svg" alt="Bar chart of the eighteen phases. Phases 0, 1 and 2 are closed, and the other fifteen are still to do.">
</picture>

<details>
<summary>The phases as a table</summary>

| Phase | | Checklist items done | State |
| ---: | --- | ---: | --- |
| 0 | Project foundation | 15 of 15 | Closed |
| 1 | Core runtime | 20 of 20 | Closed |
| 2 | File system and PK3 | 18 of 18 | Closed |
| 3 | Game data | 0 of 21 | To do |
| 4 | Collision | 0 of 16 | To do |
| 5 | QVM | 0 of 23 | To do |
| 6 | Network messages | 0 of 20 | To do |
| 7 | Server | 0 of 21 | To do |
| 8 | Client and demos | 0 of 18 | To do |
| 9 | Renderer I: Metal 4, materials, 2D | 0 of 17 | To do |
| 10 | Renderer II: the world | 0 of 20 | To do |
| 11 | Renderer III: models and effects | 0 of 17 | To do |
| 12 | Audio on PHASE | 0 of 23 | To do |
| 13 | Playable game | 0 of 20 | To do |
| 14 | Bots and single player | 0 of 20 | To do |
| 15 | Multiplayer | 0 of 25 | To do |
| 16 | Player experience | 0 of 15 | To do |
| 17 | Team Arena, mods and release | 0 of 18 | To do |

</details>

The [design document](https://claude.ai/artifact/3FQ68D4HCpVxwVGZbncsNC) holds the full plan and every checkbox.
There is a [snapshot](Docs/DesignDoc.html) in this repository, and an audit record for each closed phase:
[0](Docs/audit-phase0.md), [1](Docs/audit-phase1.md), [2](Docs/audit-phase2.md).

## Screenshots

This is the whole app for now: a window that finds your copy of the game and says whether it is complete.

| Before you choose a folder | With all nine archives found |
| :---: | :---: |
| <picture>   <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/launch-choose-dark.png">   <img src="Docs/Images/launch-choose-light.png" alt="The launch window asking for the folder of your own copy of Quake III Arena"> </picture> | <picture>   <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/launch-ready-dark.png">   <img src="Docs/Images/launch-ready-light.png" alt="The launch window after the game data was found"> </picture> |

The hall at the top and bottom of this page is an illustration made for it, not a screenshot. Pictures of the
game will come with the renderer, in Phases 9 to 11.

## Getting started

You need:

- a Mac with Apple Silicon and macOS 27;
- Xcode 27, which has Swift 6.4;
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), if you change `project.yml` or run the full check;
- your own *Quake III Arena*, updated to 1.32: the `baseq3` folder with `pak0.pk3` to `pak8.pk3`.

Get the source and open the project, then press Run:

```sh
git clone https://github.com/Jenavieve-Rose/SwiftQuake3.git
cd SwiftQuake3
open SwiftQuake3.xcodeproj
```

Or run the engine's tests without Xcode's window:

```sh
swift test --package-path Engine
```

| Command | What it does |
| --- | --- |
| `swift test --package-path Engine` | Runs the engine's tests |
| `Scripts/verify.sh` | Runs everything a phase has to pass: lint, import rules, Debug and Release builds, all tests, and the tests again under Thread Sanitizer |
| `Scripts/parity.sh` | Rebuilds the reference programs and checks every pinned capture. Also needs `cmake` and SDL2; see [Reference](Reference/README.md) |
| `Scripts/readme-figures.py` | Redraws the charts on this page |
| `xcodegen generate` | Rebuilds the Xcode project from `project.yml` |

Some tests read the real game. They look for `baseq3` in a `Game3` or `Game Files` folder above this one, or
where `SWIFTQUAKE3_DATA` points, and are skipped when it isn't there.

## How it works

### The engine in layers

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/layers-dark.svg">
  <img src="Docs/Images/layers-light.svg" alt="Diagram of six layers of modules. Foundation, Commands, FileSystem and Host have working code, as does the app. The other nine modules and q3tool are planned.">
</picture>

### Finding a file

Quake III keeps its game in PK3 archives, which are ZIP files. Newer archives replace files in older ones, and a
mod comes before the base game. This example is a shortened version of one of the port's own tests:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/search-dark.svg">
  <img src="Docs/Images/search-light.svg" alt="Diagram of the search order for who.txt. The mod folder of saved files is tried first, then the mod archive, which has the file. Later places are never reached.">
</picture>

Using it from Swift takes a few lines:

```swift
let folders = GameFolders(data: quakeFolder, saved: GameFolders.defaultSavedFolder)
let files = try GameFileSystem(folders: folders)

files.listFiles(in: "maps", extension: ".bsp")      // every map you have
let map = try files.contents(of: "maps/q3dm1.bsp")  // its bytes, or nil
```

Archived files are checked against their CRC-32, and a damaged archive gives an error that names the file, the
section and the offset. Nothing can be written outside the folder for saved files.

### What the game is made of

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/retail-dark.svg">
  <img src="Docs/Images/retail-light.svg" alt="Two bar charts of the retail game by kind of file. There are most JPEG images, 1,132, but sounds take the most space, 219 MB.">
</picture>

<details>
<summary>The same figures as a table</summary>

| Kind | Files | Size unpacked |
| --- | ---: | ---: |
| JPEG images | 1,132 | 26.6 MB |
| TGA images | 787 | 78.5 MB |
| Sounds (WAV) | 614 | 218.9 MB |
| Models (MD3) | 372 | 60.4 MB |
| Skins | 288 | under 0.1 MB |
| Maps (BSP) | 36 | 132.7 MB |
| Bot maps (AAS) | 36 | 28.6 MB |
| Shader scripts | 30 | 0.6 MB |
| Videos (RoQ) | 11 | 122.6 MB |

</details>

### Where it is going

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/actors-dark.svg">
  <img src="Docs/Images/actors-light.svg" alt="Planned timeline with four lanes: server, client, renderer and audio, whose work overlaps in time.">
</picture>

## How it is checked

"It looks right" isn't enough for a game people know by heart. id's own C files are compiled and run, what they do
is recorded, and the port has to do the same.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/proof-dark.svg">
  <img src="Docs/Images/proof-light.svg" alt="Diagram. One script runs through the original C files and through SwiftQuake3, and the rows each gives are compared.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/parity-dark.svg">
  <img src="Docs/Images/parity-light.svg" alt="14,163 lines of reference captures. 11,174 are maths. The others cover commands and variables, keys and editing, the file system, the frame clock, text, and the identity of the reference build.">
</picture>

- **A gate for every phase.** A phase closes only when all its tests pass and its code audit is clean.
- **Faults on purpose.** The Phase 2 audit planted twelve mistakes in the code, one at a time. The tests caught all
  of them.
- **Differences are written down.** Where the port leaves id's behaviour on purpose, such as a buffer overrun or a
  path that climbs out of its folder, [DIFFERENCES.md](Reference/DIFFERENCES.md) says so.

## The size of the job

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/source-dark.svg">
  <img src="Docs/Images/source-light.svg" alt="Bar chart of lines of C to port. The engine has 113,894 lines, the largest part being the bots with 34,690. The game modules have 119,673, the largest being the rules with 50,502.">
</picture>

The engine comes first. The game modules start out as the bytecode Quake III ships, and become native Swift
before version 1.0.

## FAQ

**Can I play it?**
Not yet. Phase 13 is the first playable game.

**Does it come with Quake III?**
No. You need your own copy. No game data is in this repository, and none ever will be.

**Will my mods work?**
That is the plan. Mods made as QVM bytecode will run unmodified. Mods that need a Windows or Linux library won't.

**Will I be able to play online?**
Yes, from Phase 15, with the original 1.32 and with ioquake3.

**Why not use ioquake3?**
If you want to play today, do: it is excellent. SwiftQuake3 is for a Mac-native engine in modern Swift.

**What about Intel Macs, iPhone or iPad?**
They aren't planned for version 1.0.

## Finding your way around

| Folder | What is in it |
| --- | --- |
| [`App`](App) | The Mac app |
| [`Engine/Sources`](Engine/Sources) | The thirteen engine modules, and `q3tool` |
| [`Engine/Tests`](Engine/Tests) | The tests, with the pinned captures beside them |
| [`Reference`](Reference/README.md) | The programs that record what the original code does |
| [`Docs`](Docs) | The design document's snapshot and the phase audits |
| [`Scripts`](Scripts) | The checks every phase has to pass |

## Reporting issues

Found something that differs from Quake III Arena 1.32b?
[Open an issue](https://github.com/Jenavieve-Rose/SwiftQuake3/issues) and say what you did, what you saw, and what
the original does. Please don't attach game files.

## Licence

SwiftQuake3 is free software under the GPL, version 2 or later, like the source it is ported from. See
[`COPYING`](COPYING) and [`NOTICE`](NOTICE).

Quake III Arena is a registered trademark of id Software LLC. SwiftQuake3 is not affiliated with or endorsed by
id Software, Bethesda or ZeniMax.

## Credits

- **id Software**, for *Quake III Arena* and for releasing its source.
- **The [ioquake3](https://ioquake3.org) project**, for keeping the game alive. It is used here for comparison only:
  none of its code is part of the port.
- **[OpenFAKK2](https://github.com/JesseLye/OpenFAKK2)**, whose README this page is modelled on.

<p align="center">
  <img src="Docs/Images/arena.jpg" alt="Another view of the illustrated hall, with a jump pad on the walkway and lava below">
</p>
