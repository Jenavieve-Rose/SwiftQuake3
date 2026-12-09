<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Where the reference differs from Quake III Arena 1.32b

The runnable reference is ioquake3 (`ioq3-main`), not id's 1.32b. The id source in
`Quake-III-Arena/code` defines correct behaviour (design doc D-6, risk R11); this file lists every
difference found so far that a parity test could trip over, and what the test does about it.

Add a row in the phase that finds a difference. A capture may only be pinned for behaviour where
the two trees agree, or where the row below says how the difference is neutralised.

## Found

| Area | id 1.32b | ioquake3 reference | Consequence for parity tests | Found |
| --- | --- | --- | --- | --- |
| Network protocol | `PROTOCOL_VERSION 68` (`qcommon.h`) | `PROTOCOL_VERSION 71`, with `PROTOCOL_LEGACY_VERSION 68`; the `protocol` cvar reads 68 (`reference-identity.tsv`) | Captures so far use the legacy protocol 68 path. Protocol 71 is in scope (design doc D-15, owner's call of 9 Dec 2026): ioquake3 is its only reference, and its captures arrive with chunks 6.8 and 15.8 | 0.6 |
| Command buffer size | `MAX_CMD_BUFFER 16384` (`cmd.c`) | `MAX_CMD_BUFFER 128*1024` | The 16,384-byte overflow case of T1.2 is tested against the id source by hand-written expectation, not against a capture | 0.6 |
| Cvar table size | `MAX_CVARS 1024` (`cvar.c`) | `MAX_CVARS 2048` | The 1,024-cvar limit of T1.4 is tested against the id source, not against a capture | 0.6 |
| Command tokenizer | `Cmd_TokenizeString` (`cmd.c`) | The same function body with an `ignoreQuotes` switch, off for `Cmd_TokenizeString`; ioquake3 adds `Cmd_TokenizeStringIgnoreQuotes` and `Cmd_Args_Sanitize` | None: `command-tokens.tsv` is valid for 1.32b. The two additions are not ported | 0.6 |
| Random seed | `srand(Com_Milliseconds())` when a server spawns (`sv_init.c`) | `Com_InitRand` seeds from system randomness at start-up (`common.c`), and `Com_RandomBytes` also asks the system | The harness injects the seed (`SQ3_SEED`) and turns system randomness off, so runs repeat. Where the seed is consumed differs: check before pinning any trace that depends on `rand()` | 0.6 |
| Config file of a dedicated server | `q3config.cfg` (`common.c`) | `q3config_server.cfg` (`Q3CONFIG_CFG` in `qcommon.h`) | Captures run with an empty home folder, so no config is read. The port writes `q3config.cfg` | 0.6 |
| Search path | Base path and home path | Adds the folder of the binary and further optional paths (`reference.log` lists them) | Captures set `fs_basepath` and `fs_homepath` to a private folder that links the nine id archives only | 0.6 |

## Harness-only changes

These are ours, made by `patches/` and the build options, and are not differences between the two engines.

| Change | Why |
| --- | --- |
| arm64 only, `-ffp-contract=off`, no link-time optimisation | The port's one architecture; no fused multiply-add anywhere in the binary (risk R1), which `build.py` checks |
| `renderergl1` linked into the client, `renderergl2` not built | The classic renderer is the one that descends from 1.32b's |
| No game libraries, no QVM compiler | The reference runs the retail `qagame`, `cgame` and `ui` bytecode from `pak8.pk3`, as the port does |
| OpenAL, HTTP download, Ogg codecs, VoIP and Mumble off | Not in 1.32b |
| Client links the installed SDL2, not ioquake3's bundled binary | macOS refuses to load the bundled, unsigned library |
| Version string `1.36_sq3-reference` | A patched build must not pass for stock ioquake3 |
| Injected clock, injected seed, `sq3_*` commands | Repeatable captures |

## To check when its phase arrives

- Which bytecode path the reference takes on arm64 (interpreter or a compiler) and whether that changes any float result (Phase 5).
- File-system behaviour ioquake3 changed for security: QVM and config loading rules, `fs_homepath` layout, pure-server checks (Phases 2 and 15).
- Message and snapshot limits ioquake3 raised or bounds it added (Phases 6 to 8).
- `renderergl1` changes since 1.32b that alter draw order or shader parsing (Phases 9 to 11).
