<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Comparison harness

The runnable reference for SwiftQuake3's parity tests: ioquake3, built from the workspace's
`ioq3-main` for arm64 with small capture hooks. It is used for **comparison only**. No ioquake3
code is ported, linked or shipped, and where ioquake3 and id's 1.32b source disagree, the id source
wins ([DIFFERENCES.md](DIFFERENCES.md)).

Run it with `Scripts/parity.sh`.

| File | Purpose |
| --- | --- |
| `build.py` | Checks `ioq3-main` against the pinned digest, copies it, adds `capture/`, applies `patches/` and builds with CMake into `Reference/build` (ignored by git): `ioq3ded` and `ioquake3`, arm64 only, `-ffp-contract=off`, `renderergl1` linked in, no game libraries. Fails if either binary contains a fused multiply-add instruction |
| `ioq3-source.sha256` | Digest of the exact `ioq3-main` files the fixtures were captured from. Re-pin with `build.py --pin-source` only together with re-capturing every fixture |
| `patches/01-arm64-scalar-build.patch` | Build settings ioquake3 hard-codes: arm64 only, no link-time optimisation |
| `patches/02-capture-hooks.patch` | The five call sites of the hooks: seed, system randomness, clock, command registration, source list |
| `capture/sq3_capture.c`, `.h` | The injected seed (`SQ3_SEED`), the injected clock (`SQ3_CLOCK_STEP_MSEC`: every read advances it by that many milliseconds) and the `sq3_*` capture commands |
| `reproduce.py` | Builds, runs the captures in a private folder that links only `pak0.pk3` … `pak8.pk3`, and compares them with `Fixtures/` byte for byte. Stops if ioquake3 reports an archive that fails id's checksum |
| `inputs/` | Capture inputs |
| `Fixtures/` | Pinned traces. A fixture moves into the test target that consumes it when that test is written |
| `captures/` | The latest run's output and `reference.log` (ignored by git) |

## Traces

Tab-separated text. A backslash is written `\\` and every byte outside printable ASCII `\xNN`.

| Fixture | Command | Rows | Consumer |
| --- | --- | --- | --- |
| `reference-identity.tsv` | `sq3_identity` | Version, architecture, protocols, the first three values of the seeded generator, two clock intervals | The harness itself: proves the build settings and both injections |
| `command-tokens.tsv` | `sq3_tokens` over `inputs/command-lines.txt` | Per input line: `Cmd_Argc()`, `Cmd_Args()`, then each `Cmd_Argv()` | T1.2, `CommandTokenizer` (Phase 1) |

What `command-tokens.tsv` already shows about `Cmd_TokenizeString` (`cmd.c`), all of which the
Swift tokenizer has to reproduce:

- `char` is signed, so outside quotes every byte of 0x80 or more counts as whitespace: `café au lait`
  is three tokens, `caf`, `au`, `lait` (line 29). Inside quotes the bytes survive (line 30).
- `//` ends the line even in the middle of a word (`a//b` gives `a`), and `/* */` splits a word
  (`x/*y*/z` gives `x`, `z`). Neither is a comment inside quotes.
- A quote starts a new token in the middle of a word (`a"b"c` gives `a`, `b`, `c`), an unterminated
  quote runs to the end of the line, and `\"` is not an escape.

## Requirements

`cmake`, the Xcode command-line tools, and an installed SDL2 (`brew install sdl2`). The SDL2 binary
bundled with ioquake3 is not used: it is a downloaded, unsigned library that macOS refuses to load.
The retail data is read through links and never modified.
