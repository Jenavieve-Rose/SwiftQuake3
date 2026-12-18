<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
<h1 align="center">SwiftQuake3</h1>

<p align="center"><i>Quake III Arena's engine, rebuilt in Swift for Apple Silicon</i></p>

<p align="center">
  <a href="https://store.steampowered.com/app/2200/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2200/0000000283.1920x1080.jpg" alt="Quake III Arena: a rocket launcher held above an open courtyard, with gargoyles on its pillars"></a>
  <br>
  <sub>The original <i>Quake III Arena</i>. Screenshot: id Software / Bethesda Softworks, from <a href="https://store.steampowered.com/app/2200/">Steam</a>.</sub>
</p>

<p align="center">
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.4-F05138?logo=swift&amp;logoColor=white" alt="Swift 6.4"></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-27%2B-000000?logo=apple&amp;logoColor=white" alt="macOS 27+"></a>
  <a href="#getting-started"><img src="https://img.shields.io/badge/arm64-Apple%20Silicon%20only-5e5ce6" alt="Apple Silicon only"></a>
  <a href="https://developer.apple.com/metal/"><img src="https://img.shields.io/badge/Metal-4-8e8e93" alt="Metal 4"></a>
  <a href="https://developer.apple.com/documentation/phase"><img src="https://img.shields.io/badge/audio-PHASE-8e44ad" alt="PHASE audio"></a>
  <a href="COPYING"><img src="https://img.shields.io/badge/licence-GPL--2.0--or--later-blue" alt="Licence: GPL-2.0-or-later"></a>
  <a href="#current-state"><img src="https://img.shields.io/badge/roadmap-14%20of%2018%20phases%20closed-2ea043" alt="Roadmap: 14 of 18 phases closed"></a>
</p>

<p align="center">
  <a href="#what-is-swiftquake3">What it is</a> ·
  <a href="#current-state">Current state</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="#the-history-of-quake-iii-arena">History</a> ·
  <a href="#how-the-original-engine-worked">The original engine</a> ·
  <a href="#how-the-port-works">The port</a> ·
  <a href="#how-it-is-checked">How it is checked</a> ·
  <a href="#faq">FAQ</a>
</p>

## What is SwiftQuake3?

SwiftQuake3 is a ground-up port of id Software's *Quake III Arena* (1999), version 1.32b, to Swift for
Apple Silicon Macs. It brings none of the game: you need your own copy.

- **Faithful to the original.** id's released source decides what is right. The port is compared with that
  code's real output, step by step, down to its quirks.
- **Made for the Mac.** Metal 4 draws, PHASE plays the sound and Network.framework will carry the
  packets. There are no third-party libraries, and no C in the app.
- **Your game, untouched.** The rules, HUD and menus will run from the bytecode in your own archives, so mods
  can work too. Your game folder is only ever read.

| 14 of 18 | 627 | 279,235 | 0 |
| :---: | :---: | :---: | :---: |
| phases closed | engine tests, all passing | lines of reference captures matched | third-party libraries |

## Current state

> [!IMPORTANT]
> **Playable by yourself, against bots.** The app plays the intro, the menus, any map and the single-player tiers
> against bots, on your own copy of the game. Multiplayer over a network comes next.

**Working today**

- The console: commands, variables, key bindings, scripts and `q3config.cfg`, with id's limits and messages.
- The frame clock, and the exact maths the physics will need.
- The file system: PK3 archives, id's search order, mods, the checks pure servers make, and saved files.
- The game's data: maps, models, images, material scripts, sounds, skins and fonts are decoded, on several cores
  at once. Except for maps, every one in the retail archives comes out as id's own code decodes it.
- Collision: what a point, a box or a capsule hits on its way through a map, curved surfaces and turned doors
  included, and which parts of a map can be seen from where. On all 36 retail maps the results are id's, to the last bit.
- The game's bytecode, which holds the rules, the HUD and the menus. It runs in a sandbox, with the same results and
  the same memory as in id's interpreter. It can also be [translated to Swift](#game-code-the-same-bytes-twice) before
  you build, which makes it two to five times as fast.
- Network messages: every byte that a Quake III server and client send each other is written and read as id's code does
  it, and so are the packets and IPv6 addresses of today's servers. Nothing is sent over a network yet.
- The server: it loads a map, runs the game, lets players join over the loopback and sends them snapshots, with
  the operator's commands. Its packets are id's, byte for byte, and it builds each player's snapshot on its own core.
- The game's rules in Swift: movement, players, combat, items, doors and triggers, and team games, beside the
  bytecode. Fed the same moves, both write the same lines and the same state, frame after frame.
- The client: it connects over the loopback, reads snapshots, turns keys and mouse into id's commands, runs the HUD
  and menu bytecode, and records and plays demos. Played without a screen, the retail demo asks for the same pictures
  and sounds as id's own client, call for call.
- The HUD and effects in Swift: the client game's code, beside its bytecode. Both play the retail demo to the same
  calls, every frame.
- The renderer's foundation on Metal 4: every retail image is prepared and every material script built as id's code
  does it, byte for byte, and the shaders' colours and texture coordinates are worked out on the GPU. Menus, text,
  films and screenshots draw: the retail main menu matches a screenshot of id's renderer, all but the 3D banner, which
  comes with models.
- The world on Metal 4: a map loads, and each view marks, culls, sorts and lights it as id's code does, surface for
  surface, on the 150 views of three retail maps the tests compare. Seen from seven named places, `q3dm1` matches screenshots of id's renderer. The lightmaps share
  atlas pages, and the work of each frame is split across cores, with the same picture either way.
- Models and effects: MD3 models with skins and tags, sprites, beams, rails and lightning, every vertex deform (on
  the GPU, checked against a bit-exact Swift copy), the sky, fog, mirrors and portals, marks, flares and shadows, each
  checked against id's own code or screenshots of id's renderer. A whole retail demo plays through the Metal renderer
  with Apple's validation layers on and not one message.
- Sound on PHASE: id's own rules choose which sound plays on which channel, call for call with id's code over a
  whole retail demo. PHASE places each sound in 3D as ioquake3's OpenAL sound did, source for source against a
  recording of it, with Doppler, the room's reverb and the map's walls blocking sound; `s_spatialMode classic` is
  the dry 1.32b original. Music runs from its introduction into its loop without a gap. Until the game is
  playable, `q3tool listen --data <folder> four` plays a retail demo's sound in real time.
- The game in the app: choose your folder, and it plays the intro films, the menus and any map, with the server,
  client, renderer and sound each on its own core.
- Bots and single player: id's bot library in Swift, with its navigation files, route finding, movement
  prediction, goals, chat and fuzzy weights, each checked against id's own code. Three bots play `q3dm1` for 2,000
  frames to id's positions and scores, and the single-player tiers, awards and unlocks work as in 1.32b. The bots'
  own AI also runs in Swift beside the bytecode, with the same results in every scenario the tests play.
- Beyond 1.32b, and on in the app from the start: lit volumetric fog with light shafts, shadow-mapped model shadows
  and repaired volume shadows, 4× multisampling with 16× anisotropic filtering, the port's own graphics and sound
  option pages, and late latching, which turns your view by the mouse movement that comes in while a frame is
  being drawn. Each setting at id's value gives id's picture back. With all of them on, the retail `four` timedemo
  runs at about 475 frames a second on the development Mac, up from 406 before the latest round of frame-time work
  ([numbers](Docs/perf-baseline.md)).

**Not yet**

- A second player over the network.
- *Team Arena* and mods.
- Ready-made downloads: you [build it yourself](#getting-started).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/roadmap-dark.svg">
  <img src="Docs/Images/roadmap-light.svg" alt="Bar chart of the eighteen phases. Phases 0 to 14 are closed, though two tests of Phase 7 wait for Phase 15, and the other three are still to do.">
</picture>

<details>
<summary>The phases as a table</summary>

| Phase | | Checklist items done | State |
| ---: | --- | ---: | --- |
| 0 | Project foundation | 15 of 15 | Closed |
| 1 | Core runtime | 20 of 20 | Closed |
| 2 | File system and PK3 | 18 of 18 | Closed |
| 3 | Game data | 21 of 21 | Closed |
| 4 | Collision | 16 of 16 | Closed |
| 5 | QVM | 23 of 23 | Closed |
| 6 | Network messages | 20 of 20 | Closed |
| 7 | Server | 25 of 27 | Closed; two tests wait for Phase 15 |
| 8 | Client and demos | 23 of 23 | Closed |
| 9 | Renderer I: Metal 4, materials, 2D | 17 of 17 | Closed; one test re-runs on the whole screen at Phase 11 |
| 10 | Renderer II: the world | 20 of 20 | Closed |
| 11 | Renderer III: models and effects | 17 of 17 | Closed |
| 12 | Audio on PHASE | 23 of 23 | Closed |
| 13 | Playable game | 25 of 25 | Closed; the rest of its Thread Sanitizer run waits for Phase 15 |
| 14 | Bots and single player | 26 of 26 | Closed; its Thread Sanitizer run waits for Phase 15 |
| 15 | Multiplayer | 0 of 25 | To do |
| 16 | Player experience | 0 of 13 | To do |
| 17 | Team Arena, mods and release | 0 of 18 | To do |

</details>

The [design document](https://claude.ai/artifact/3FQ68D4HCpVxwVGZbncsNC) holds the full plan and every checkbox.
There is a [snapshot](Docs/DesignDoc.html) in this repository, and an audit record for each closed phase:
[0](Docs/audit-phase0.md), [1](Docs/audit-phase1.md), [2](Docs/audit-phase2.md), [3](Docs/audit-phase3.md),
[4](Docs/audit-phase4.md), [5](Docs/audit-phase5.md), [6](Docs/audit-phase6.md), [7](Docs/audit-phase7.md),
[8](Docs/audit-phase8.md), [9](Docs/audit-phase9.md), [10](Docs/audit-phase10.md),
[11](Docs/audit-phase11.md), [12](Docs/audit-phase12.md), [13](Docs/audit-phase13.md), [14](Docs/audit-phase14.md).

## The app today

The app starts with a window that finds your copy of the game and says whether it is complete; then it plays.

| Before you choose a folder | With all nine archives found |
| :---: | :---: |
| <picture>   <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/launch-choose-dark.png">   <img src="Docs/Images/launch-choose-light.png" alt="The launch window asking for the folder of your own copy of Quake III Arena"> </picture> | <picture>   <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/launch-ready-dark.png">   <img src="Docs/Images/launch-ready-light.png" alt="The launch window after the game data was found"> </picture> |

Every other game picture on this page shows the original games, not this port.

## Getting started

You need:

- a Mac with Apple Silicon and macOS 27;
- Xcode 27, which has Swift 6.4;
- Xcode's Metal toolchain, which compiles the renderer's shaders and is a separate download:
  `xcodebuild -downloadComponent MetalToolchain`;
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
| `Scripts/verify.sh` | Runs what a phase has to pass: lint, import rules, Debug and Release builds, and the phase's own tests, optimised and again under Thread Sanitizer (`--all` runs every test) |
| `Scripts/parity.sh` | Rebuilds the reference programs and checks every pinned capture. Also needs `cmake` and SDL2; see [Reference](Reference/README.md) |
| `Scripts/translate-qvms.sh` | Turns the bytecode in your copy of the game, Team Arena and mods included, into Swift for the next build. An optimised build then takes some minutes longer |
| `Scripts/translate-test-programs.sh` | Does the same for the made-up programs that a test compares |
| `swift run --package-path Engine q3tool listen --data <folder> four` | Plays the sound of the retail demo `four` through PHASE in real time; `--set s_spatialMode classic` gives 1.32b's dry sound |
| `Scripts/readme-figures.py` | Redraws the charts on this page |
| `xcodegen generate` | Rebuilds the Xcode project from `project.yml` |

Some tests read the real game. They look for `baseq3` in a `Game3` or `Game Files` folder above this one, or
where `SWIFTQUAKE3_DATA` points, and are skipped when it isn't there.

## The history of Quake III Arena

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/timeline-dark.svg">
  <img src="Docs/Images/timeline-light.svg" alt="Timeline. March 1998: a new renderer for 3D cards only. June 1998: multiplayer only. November 1998: mods in C on a virtual machine. January 1999: shown at Macworld. April 1999: Q3Test. May 1999: second processor support. August 1999: compiled bytecode. December 1999: release. December 2000: Team Arena. August 2005: source released.">
</picture>

### A smaller plan that grew

In March 1998 John Carmack set out a cautious plan: put a completely new renderer under *Quake II*'s game and network
code, and leave the rest for a later project. The renderer would need a 3D card. There would be no software fallback,
at a time when many players had no such card.[^plan98]

By June the plan had changed. The game was now called *Quake Arena*, and the story campaign was gone. Carmack argued
that earlier games had been two designs pulling against each other, and that dropping one would let id do the other
properly. One player would climb a ladder of computer opponents.[^plan98]

<p align="center">
  <a href="https://www.gog.com/en/game/quake_iii_arena"><img src="https://images.gog-statics.com/a0de326d4b89142f7c4e466e9322fa4a7bb9666e5d1082d71af5f81156b64774_product_card_v2_mobile_slider_639.jpg" width="49%" alt="Plasma fire hits Crash in a room of metal panels"></a>
  <a href="https://www.gog.com/en/game/quake_iii_arena"><img src="https://images.gog-statics.com/0f8e7e061eb9db0d9327d81f1cd7621708c777728b2fee1eb02c400f2cb5a314_product_card_v2_mobile_slider_639.jpg" width="49%" alt="A rocket explodes in a red stone courtyard"></a>
  <a href="https://store.steampowered.com/app/2200/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2200/0000000284.600x338.jpg" width="49%" alt="A skeletal fighter beside a floating power-up under a red sky"></a>
  <a href="https://store.steampowered.com/app/2200/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2200/0000000287.600x338.jpg" width="49%" alt="A muscular fighter holding a plasma gun"></a>
</p>

<sub>*Quake III Arena*. Screenshots: id Software / Bethesda Softworks, from [GOG](https://www.gog.com/en/game/quake_iii_arena) (top) and [Steam](https://store.steampowered.com/app/2200/) (bottom).</sub>

### The team

The studio was small. Carmack, Robert Duffy and Jim Dosé are credited as programmers; Graeme Devine, Tim Willits and
Jennell Jaquays as designers; Adrian Carmack, Kevin Cloud and Kenneth Scott as artists. Sonic Mayhem and Front Line
Assembly made the music.[^wiki]

<a href="https://commons.wikimedia.org/wiki/File:John_Carmack_-_QuakeCon_2008_-_07.jpg"><img align="right" hspace="12" width="230" src="https://thumb.wikimedia.org/wikipedia/commons/thumb/5/50/John_Carmack_-_QuakeCon_2008_-_07.jpg/960px-John_Carmack_-_QuakeCon_2008_-_07.jpg" alt="John Carmack on stage with a microphone"></a>

The bots nearly sank it. They had been handed to one programmer and left unchecked, and by March 1999 they didn't work.[^ai]
The answer came from the mod scene. Devine and Christian Antkow tried the bots that fans had made, and one set was
good enough to pass for people. Its author, a Dutch student named Jan Paul van Waveren, was brought in to write
Quake III's.[^shack]

Balance was settled by argument. Devine recalls that everyone joined in, and that the shotgun alone was fought over for
its rate of fire, its spread and its damage.[^shack] Players argued too: in June 1999 Carmack tried to take out strafe
jumping, which he saw as a bug, and the mail poured in.[^plan99] It is still in the game.

### Testing in public

Carmack showed the game at Macworld in January 1999 and promised Windows, Mac and Linux versions together. Q3Test
followed on 24 April, on the Mac first. That was deliberate: a smaller crowd would find the obvious bugs before the big
one arrived.[^plan99] It also brought the first attacks on servers, with broken packets sent to crash them.[^shack]

The game shipped on 2 December 1999. *Team Arena* followed a year later, and versions for the Dreamcast, PlayStation 2
and Xbox 360 after that.[^wiki] Carmack's verdict as it went out: "I am very happy with how Q3 turned out."[^plan99]

<sub>Photo, right: John Carmack at QuakeCon 2008, by [QuakeCon](https://commons.wikimedia.org/wiki/File:John_Carmack_-_QuakeCon_2008_-_07.jpg), [CC BY 2.0](https://creativecommons.org/licenses/by/2.0).</sub>

### The games built on it

The engine was licensed widely, and became known as id Tech 3. On 19 August 2005 id released its source under the
GPL,[^wiki] and a second family of free games grew from that.

| Star Trek: Voyager – Elite Force (2000) | Return to Castle Wolfenstein (2001) | Medal of Honor: Allied Assault (2002) |
| :---: | :---: | :---: |
| <a href="https://www.gog.com/en/game/star_trek_voyager_elite_force"><img src="https://images.gog-statics.com/0b3875763607e05bf5466a4ea69ebf67ee0ba26143dd3e5ad7ec9e161d9806c8_product_card_v2_mobile_slider_639.jpg" width="270" alt="Star Trek: Voyager – Elite Force, an away team in an alien cavern"></a> | <a href="https://store.steampowered.com/app/9010/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/9010/0000002411.600x338.jpg" width="270" alt="Return to Castle Wolfenstein, a soldier in front of a tank"></a> | <a href="https://www.gog.com/en/game/medal_of_honor_allied_assault_war_chest"><img src="https://images.gog-statics.com/ac0e17047d27f0c46e5f0bdae664678f70b6cf54d6a8271c83e64091e44d7c27_product_card_v2_mobile_slider_639.jpg" width="270" alt="Medal of Honor: Allied Assault, soldiers leaving a landing craft"></a> |
| **Jedi Knight II: Jedi Outcast (2002)** | **Soldier of Fortune II (2002)** | **Star Trek: Elite Force II (2003)** |
| <a href="https://store.steampowered.com/app/6030/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/6030/ss_e8c2e29b61620b6fefa566fdde68e03bad51c9ff.600x338.jpg" width="270" alt="Jedi Outcast, a lightsaber fight with stormtroopers"></a> | <a href="https://www.gog.com/en/game/soldier_of_fortune_ii_double_helix_gold_edition"><img src="https://images.gog-statics.com/e6e4eb2f11368de8b4759ff99b12bc76b97e4fc5262286a567d3b8188bf18a7e_product_card_v2_mobile_slider_639.jpg" width="270" alt="Soldier of Fortune II, a helicopter on a mountain pad"></a> | <a href="https://www.gog.com/en/game/star_trek_elite_force_ii"><img src="https://images.gog-statics.com/167ec050fa385866f970d662bc57e67d1d5f185b9d71de930215057acadb3e8a_product_card_v2_mobile_slider_639.jpg" width="270" alt="Elite Force II, Starfleet Academy in daylight"></a> |
| **Jedi Knight: Jedi Academy (2003)** | **Call of Duty (2003)** | **Quake Live** |
| <a href="https://store.steampowered.com/app/6020/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/6020/ss_c8dbb6346a948e122ac7de4b87a7299108974a00.600x338.jpg" width="270" alt="Jedi Academy, a green lightsaber under a yellow sky"></a> | <a href="https://store.steampowered.com/app/2620/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2620/0000000686.600x338.jpg" width="270" alt="Call of Duty, soldiers beside a half-track at night"></a> | <a href="https://store.steampowered.com/app/282440/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/282440/ss_56b18b44130767b03bce7daba26c5290a56ea2ef.600x338.jpg" width="270" alt="Quake Live, a railgun beam across a courtyard"></a> |

| OpenArena (free) | Tremulous (free) |
| :---: | :---: |
| <a href="https://commons.wikimedia.org/wiki/File:OpenArena_0.8.8_rocket.jpg"><img src="https://thumb.wikimedia.org/wikipedia/commons/thumb/a/a0/OpenArena_0.8.8_rocket.jpg/960px-OpenArena_0.8.8_rocket.jpg" width="400" alt="OpenArena, a rocket launcher in a dark industrial arena"></a> | <a href="https://commons.wikimedia.org/wiki/File:Tremulous_-_human_base_goons.jpg"><img src="https://thumb.wikimedia.org/wikipedia/commons/thumb/4/40/Tremulous_-_human_base_goons.jpg/960px-Tremulous_-_human_base_goons.jpg" width="400" alt="Tremulous, aliens attacking a human base"></a> |

<sub>Each picture links to its source, and they are all listed under [picture credits](#picture-credits).</sub>

Others include *American McGee's Alice*, *Heavy Metal: F.A.K.K. 2* and *Wolfenstein: Enemy Territory*. Some studios
rewrote large parts of the engine, so they don't all behave like Quake III.

## How the original engine worked

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/classic-dark.svg">
  <img src="Docs/Images/classic-light.svg" alt="Diagram. Radiant draws the level, q3map works out its BSP tree, visibility and lightmaps, and bspc its bot areas. In play, the server runs game.qvm and the bots; the client runs cgame.qvm and ui.qvm.">
</picture>

### A server and a client, always

Even a game against bots is a network game: a server and a client run inside one program. The server owns the world
and moves it forward 20 times a second. The client draws as fast as it can, and predicts its own player's movement with
the same code the server uses, so that moving feels instant.

### Network: send what changed

Quake III uses UDP and never waits for a lost packet, because by then the news is old. The server remembers the last 32
snapshots it sent each player. Each new one holds only the differences from the newest snapshot that player confirmed,
squeezed with Huffman coding.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/snapshots-dark.svg">
  <img src="Docs/Images/snapshots-light.svg" alt="Diagram of four snapshots. The first holds everything. The second, holding the changes since the first, is lost. The third again holds the changes since the first, so it covers the loss. The fourth holds the changes since the third.">
</picture>

One rule covers every case. If a player has confirmed nothing, they are sent everything. If a packet is lost, the next one
already includes what it held. Devine, who wrote compression for it, calls the networking the game's big success.[^shack]

### Renderer: curves and shaders

| Curved architecture | A teleporter's shader |
| :---: | :---: |
| <a href="https://store.steampowered.com/app/2200/"><img src="https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2200/0000000285.600x338.jpg" width="400" alt="Two fighters in a hall with a vaulted, curved corridor"></a> | <a href="https://www.gog.com/en/game/quake_iii_arena"><img src="https://images.gog-statics.com/d3e982fee1a8fbfeff7bb435cd8da97bb4eff56114e02da3478f095d137c5df8_product_card_v2_mobile_slider_639.jpg" width="400" alt="A glowing blue teleporter in an angled metal frame"></a> |

<sub>*Quake III Arena*. Screenshots: id Software / Bethesda Softworks, from [Steam](https://store.steampowered.com/app/2200/) (left) and [GOG](https://www.gog.com/en/game/quake_iii_arena) (right).</sub>

- **Curved surfaces.** Earlier Quakes were built from flat faces. Quake III adds patches: grids of control points that the
  engine turns into triangles while loading, with fewer of them for curves far away.
- **Shaders, before shader hardware.** An artist describes a surface in a text file, as up to eight layers. Each can
  scroll, turn, pulse or glow. Flames, slime and teleporters all come from this, on cards that could only
  blend textures.
- **Work done in advance.** The level compiler works out which rooms can see each other, and bakes the light into
  textures. While playing, the engine skips what can't be seen and draws the rest.
- **Characters in three parts.** Head, torso and legs are separate models, joined at tags. A player can run one way and aim
  another.
- **A second processor.** With `r_smp 1` one thread decides what to draw while another draws the frame before. Carmack's
  first try, in 1998, ended up slower in places. Moving it inside the renderer made it about 35% faster on average, on
  his own machine.[^plan98] [^plan99]

### Game code: C in a sandbox

Quake's mods ran in a slow language of id's own. Quake II's were native libraries: fast, but tied to one
system and free to do anything to your computer. Carmack wanted portable *and* safe. He planned on Java, then chose
plain C, compiled by a modified LCC into bytecode for a made-up processor with 60 instructions.[^plan98] That bytecode
can only touch its own block of memory.

The first version made test runs 20% slower. So Carmack had the engine translate the bytecode to machine code
as it loads, an idea he had doubted only weeks before. He wrote it in a few days, then hunted one crash by
comparing huge logs of the compiled and interpreted versions.[^plan99]

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/bytecode-dark.svg">
  <img src="Docs/Images/bytecode-light.svg" alt="Bar chart of frames per second. Q3demo1: native 52.9, compiled 50.2, interpreted 43.9. Q3demo2: native 50.1, compiled 46.5, interpreted 38.7.">
</picture>

<details>
<summary>The same figures as a table</summary>

| Frames per second | Native DLL | Compiled bytecode | Interpreted bytecode |
| --- | ---: | ---: | ---: |
| Q3demo1 | 52.9 | 50.2 | 43.9 |
| Q3demo2 | 50.1 | 46.5 | 38.7 |

</details>

That decision is why this port can exist as it does. The rules inside `pak8.pk3` are the same bytes on every
computer, so SwiftQuake3 will be able to run id's own.

### Bots: a map of areas

<a href="https://www.gog.com/en/game/quake_iii_arena"><img align="right" hspace="12" width="300" src="https://images.gog-statics.com/eddcb0c30c602aa71168d0a73f427a6b7cd75a8c2db5a7210953c94877b5a50f_product_card_v2_mobile_slider_639.jpg" alt="The bot Phobos under fire in a gothic hall"></a>

A bot doesn't look at walls. A tool called `bspc` first divides each level into areas, and works out how to get from one
to the next: by walking, jumping, swimming, or firing a rocket at your own feet. This is the area awareness system, and
its results are the `.aas` files in the game's archives.

On top of that, each character has its own preferences, held as fuzzy logic: how much it wants armour, which weapon it
loves, how well it aims. Crash, the first opponent, walks when the others run.[^shack]

<sub>Screenshot, right: *Quake III Arena*, id Software / Bethesda Softworks, from [GOG](https://www.gog.com/en/game/quake_iii_arena).</sub>

<br clear="right">

### What the port will keep

| id's way | The plan for SwiftQuake3 |
| --- | --- |
| Client and server in one program | Kept, each with its own thread |
| Snapshots and differences | Kept bit for bit, so it can play with the original |
| Shader scripts and curves | Kept, drawn with Metal 4 |
| Bytecode, interpreted or compiled on loading | Interpreted, or translated to Swift ahead of time |
| Areas and fuzzy logic for bots | Kept |
| Two renderer threads, if you ask | Four owners, always |

## How the port works

### The engine in layers

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/layers-dark.svg">
  <img src="Docs/Images/layers-light.svg" alt="Diagram of six layers of modules. Foundation, Commands, FileSystem, Assets, Collision, VM and Host have working code, as do the app and q3tool. The other six modules are planned.">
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

### Game code: the same bytes twice

The game modules run as the bytecode in your `pak8.pk3`, in one of two ways. Both give the same results.

- **The interpreter** reads one instruction after another. A module only ever sees its own block of memory, and
  a bad jump or a division by zero ends in an error message, not a crash.
- **The translator** turns the bytecode into Swift before the engine is built. Nothing is generated while you play.
  The Swift uses the same memory and the same checks, and runs only if the file is, byte for byte, the one it was made
  from. A mod that brings its own modules is interpreted until you translate those.

The translated files come from id's copyrighted game, so they stay on your computer: git ignores them.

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
  <img src="Docs/Images/parity-light.svg" alt="279,235 lines of reference captures. 11,174 are maths. Of the others the renderer has the most, 102,889; then come sound, 65,704, the server, 17,813, the bot AI, 14,548, the client and demos, 13,774, the world renderer, the virtual machine, the bots in the game, network messages, collision, bot navigation, bot scripts, game data, keys and editing, the file system, films, movement, the frame clock, commands and variables, text, and the identity of the reference build.">
</picture>

- **A gate for every phase.** A phase closes only when all its tests pass and its code audit is clean.
- **Faults on purpose.** The last two audits planted eighty-eight mistakes in the code, one at a time. Two were in code that
  did nothing and is gone, and one changes nothing that anyone can see. The other eighty-five are now caught.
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
Yes, by yourself and against bots: build the app, choose your game folder, and it plays the intro, the menus, any
map and the single-player tiers. Multiplayer arrives with Phase 15.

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
| [`Engine/Sources`](Engine/Sources) | The fourteen engine modules, and `q3tool` |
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

### Picture credits

The game pictures are the property of their owners. They are shown from the pages below, aren't covered by this
project's licence, and no copies are kept in this repository.

| Picture | Owner or author | Source |
| --- | --- | --- |
| Quake III Arena | id Software / Bethesda Softworks | [Steam](https://store.steampowered.com/app/2200/), [GOG](https://www.gog.com/en/game/quake_iii_arena) |
| Quake Live | id Software / Bethesda Softworks | [Steam](https://store.steampowered.com/app/282440/) |
| Return to Castle Wolfenstein | Gray Matter Studios / Bethesda Softworks | [Steam](https://store.steampowered.com/app/9010/) |
| Star Trek: Voyager – Elite Force | Raven Software / Activision | [GOG](https://www.gog.com/en/game/star_trek_voyager_elite_force) |
| Star Trek: Elite Force II | Ritual Entertainment / Activision | [GOG](https://www.gog.com/en/game/star_trek_elite_force_ii) |
| Soldier of Fortune II | Raven Software / Activision | [GOG](https://www.gog.com/en/game/soldier_of_fortune_ii_double_helix_gold_edition) |
| Medal of Honor: Allied Assault | Electronic Arts | [GOG](https://www.gog.com/en/game/medal_of_honor_allied_assault_war_chest) |
| Jedi Outcast and Jedi Academy | Raven Software / Lucasfilm | [Steam](https://store.steampowered.com/app/6030/), [Steam](https://store.steampowered.com/app/6020/) |
| Call of Duty | Infinity Ward / Activision | [Steam](https://store.steampowered.com/app/2620/) |
| OpenArena | OpenArena developers, GPL | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:OpenArena_0.8.8_rocket.jpg) |
| Tremulous | Screenshot by Miko3k, [CC BY-SA 2.5](https://creativecommons.org/licenses/by-sa/2.5) | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Tremulous_-_human_base_goons.jpg) |
| John Carmack, 2008 | QuakeCon, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0) | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:John_Carmack_-_QuakeCon_2008_-_07.jpg) |

The charts and diagrams are drawn by [`readme-figures.py`](Scripts/readme-figures.py), from the project's own figures and
the sources below.

[^plan98]: John Carmack, [.plan files, 1998](https://fabiensanglard.net/fd_proxy/doom3/pdfs/johnc-plan_1998.pdf).
[^plan99]: John Carmack, [.plan files, 1999](https://fabiensanglard.net/fd_proxy/doom3/pdfs/johnc-plan_1999.pdf).
[^shack]: David L. Craddock, [Rocket Jump: Quake and the Golden Age of First-Person Shooters](https://www.shacknews.com/article/101156/rocket-jump-quake-and-the-golden-age-of-first-person-shooters?page=15), Shacknews.
[^ai]: David Kushner, *Masters of Doom*, as cited in Fabien Sanglard's [Quake 3 source code review](https://fabiensanglard.net/quake3/a.i.php), which is also the best tour of the engine.
[^wiki]: Wikipedia, [Quake III Arena](https://en.wikipedia.org/wiki/Quake_III_Arena) and [id Tech 3](https://en.wikipedia.org/wiki/Id_Tech_3).
