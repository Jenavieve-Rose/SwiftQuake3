<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 5 audit: QVM

Run on 14 December 2026 against the working tree that becomes the commit `Phase 5: QVM`.
Checklist: design doc 7.4 (S1–S10) and Phase 5's own items (A5.1–A5.4).

Tools: macOS 27.2, Xcode 27.2, and the `swift` on the path is 6.4.3.

## Result

**Clean, after six fixes.** 244 package tests pass, the one that debug builds skip (T3.8) in the release step. The retail tests ran
against the owner's data, and `verify.sh` translated the retail modules and the made-up programs itself.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass | `Scripts/verify.sh` exits 0 from an empty build folder, without a build warning. The translated Swift is part of that build |
| S2 | Pass | The lint step of `verify.sh` prints nothing. Generated Swift isn't linted; the two files in `Engine/Generated` that are ours are |
| S3 | Pass | A search of `Quake3VM` and `q3tool` finds no `try!`, `as!`, `fatalError`, `precondition`, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression |
| S4 | Pass | Review against 5.3. Instructions, modules, ways to run one, shared system calls and faults are enums, and an address is a `VMAddress` |
| S5 | Pass | Review. Calls read as `machine.call(8, arguments: [levelTime])`, `machine.memory.string(at: address)` and `arguments.float(1, in: machine.memory)` |
| S6 | Pass | Every source file is under 300 lines. One function has more than 40: the interpreter's loop with its `switch` over the 60 instructions, the exception that 5.2 names. A comment says so |
| S7 | Pass | `DamagedProgramTests`: 2,000 programs with bytes changed at random are refused, or run to an answer or a fault, and all that load can be translated. `QVMProgramTests` and `MachineFaultTests` have the limits |
| S8 | Pass | Traces of id's own interpreter cover the module. Forty faults were planted one at a time, and thirty-nine are caught, some only since this audit (F-4): thirty-eight by tests, and one because the translated Swift no longer compiles. The fortieth was in code that did nothing, which is gone (F-5) |
| S9 | Pass | Every source file has the SPDX line. The three `.qvm` files that git would commit are made up by `Reference/virtualmachine.py`; the retail fixture has only numbers, sizes and checksums |
| S10 | Pass | `Scripts/check-imports.sh` passes; CryptoKit is new, for the SHA-256. Every id file cited exists in `Quake-III-Arena/code`. None of the module's distinct lines of 30 characters or more occurs in `ioq3-main/code` |

## Phase 5 items

| Id | Result | Evidence |
| --- | --- | --- |
| A5.1 | Pass | The module has no pointer at all: the memory is an array inside `VMMemory`, whose accessors mask the address or check the range. `withSpan` lends a `Span`, which can't outlive the call |
| A5.2 | Pass | The interpreter's `switch` over `Opcode`, the translator's over `OpcodeRole` and the one over `SharedSystemCall` have no `default`. The six that remain in the module are over numbers, strings and values, or in the text that the translator writes |
| A5.3 | Pass | Measured with the allocator's own log in a release build: 1,000 calls each of `ui`, `qagame` and `cgame`, with up to 178 system calls in a call, allocate nothing |
| A5.4 | Pass | The translated files contain no pointer and no `unsafe`, and use the machine only through `machine.memory`, `machine.systemCall` and the procedures' own entry and exit. Git ignores them, and `verify.sh` fails if one is tracked |

## Tests

`Scripts/parity.sh` reproduces all twenty-seven pinned captures, five of them new.

| Id | Result | Evidence |
| --- | --- | --- |
| T5.1 | Pass | `QVMProgramTests`, and `MachineTraceTests` with `operations.qvm` |
| T5.2 | Pass | `MachineTraceTests`: 10,000 sequences give id's results and memory |
| T5.3 | Pass | `VMMemoryTests` and `SharedSystemCallTests`. Every store of a program stays inside its memory |
| T5.4 | Pass | `MachineFaultTests`: each fault names the module, the instruction and the reason |
| T5.5 | Pass | `VMMemoryTests` |
| T5.6 | Pass | `QVMProgramTests`: 146,672 instructions in `qagame`, 99,903 in `cgame` and 79,994 in `ui`, and the segments' sizes |
| T5.7 | Pass | `MachineLoadingTests`: 4. Beyond what the doc asks, the three retail modules make id's system calls and leave id's memory |
| T5.8 | Pass | `TranslatedModuleTests`: results and memory against id's trace, and faults against the interpreter |
| T5.9 | Pass | `verify.sh` builds the three without a warning, and its profile step shows `qagame` 5.1, `cgame` 3.6 and `ui` 2.0 times as fast as interpreted. `TranslatedModuleTests` has the version, and the same calls and memory as id's |
| T5.10 | Pass | `MachineLoadingTests` with a made-up translation, and `TranslatedModuleTests` with the retail `ui` and one byte changed |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | T5.8 | Nine of the 10,000 sequences gave another result as Swift: operands that a jump by table hands over counted as unused, and tables among the literals weren't seen | Both are followed |
| F-2 | S7 | A module and its host that call each other sixteen deep used up a thread's stack in a debug build | Eight calls at most, then an error |
| F-3 | S1 | One `switch` with 10,000 cases took the compiler minutes, and its frame filled a thread's stack | One `switch` for each translated file |
| F-4 | S8 | Nothing noticed some limits that were off by one, an unaligned block copy, text without an end, a jump table left to the interpreter, and five more such faults | Eleven tests, and a case in another |
| F-5 | S8 | `call` put back two values that nothing had changed | The lines are gone |
| F-6 | S6 | The translator's function for one instruction had 57 lines | Branches, divisions and block copies have their own functions |

## Carried forward

- A translated procedure can't take operands that its caller left on the stack below the call. The compiler that
  made Quake III's modules never does that, and the documentation of `QVMTranslator` says so.
- The system calls of each module's host arrive with the server (Phase 7), the client (Phase 8) and the menus. Each
  adds an enum of its own numbers and asks `SharedSystemCall` first.
- `Scripts/translate-qvms.sh --team-arena` translates Team Arena's modules too. They are tested in Phase 17.
- Translated files are made before the build, so they can't be made by the app itself. Q-6 in the doc, native or
  bytecode by default, is still the owner's to answer.
