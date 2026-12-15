<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 6 audit: network messages

Run on 14 December 2026 against the working tree that becomes the commit `Phase 6: network messages`.
Checklist: design doc 7.4 (S1–S10) and Phase 6's own items (A6.1–A6.3).

Tools: macOS 27.2, Xcode 27.2, and the `swift` on the path is 6.4.3.

## Result

**Clean, after seven fixes.** 288 package tests pass, the one that debug builds skip (T3.8) in the release step. The retail
tests ran against the owner's data.

**The gate was closed by the owner, not by a green run of `verify.sh`.** The last whole run passed every step up to the
app's tests, where one networking test failed (F-7). After the fix the module's 44 tests pass and lint is clean. The owner
closed the gate while `verify.sh` was running again.

**Afterwards:** a run of `verify.sh` on a fresh clone of the commit, `0e719f0`, passed every step the same day.

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Pass, after the gate | `Scripts/verify.sh` exits 0 on a fresh clone of the commit, without a build warning; see above |
| S2 | Pass | The lint step of `verify.sh` prints nothing |
| S3 | Pass | A search of `Quake3Networking` finds no `try!`, `as!`, `fatalError`, `precondition`, `@unchecked Sendable`, `nonisolated(unsafe)` or `unsafe` expression |
| S4 | Pass | Review against 5.3. Protocols, ends, outcomes, refusals, kinds of message, addresses and connectionless packets are enums |
| S5 | Pass | Review. Calls read as `message.write(entity, from: baseline)`, `try channel.transmit(snapshot)` and `NetworkAddress("[::1]:27960")` |
| S6 | Pass | Every source file is under 300 lines, and no function has more than 40 |
| S7 | Pass | `MessageTests`: messages cut off at every byte and 400 of random bytes end in an error. `ChannelTests` has made-up parts and short packets, and `ConnectionlessTests` damaged requests to join |
| S8 | Pass | Traces of id's own code cover the module. Forty-eight faults were planted one at a time: forty-one were caught, and five more are since this audit (F-1). One was in a property that nothing used, which is gone. The last keeps a buffer that is never read again, so nothing can notice it |
| S9 | Pass | Every source file has the SPDX line. The retail fixture has only numbers, sizes and checksums |
| S10 | Pass | `Scripts/check-imports.sh` passes; Network is new, for the text of addresses. Every id file cited exists in `Quake-III-Arena/code`. None of the module's distinct lines of 30 characters or more occurs in `ioq3-main/code` |

## Phase 6 items

| Id | Result | Evidence |
| --- | --- | --- |
| A6.1 | Pass | `BitSource.next()` is the only way to a message's bits and checks the end; whole bytes check their size first. The S7 tests show it |
| A6.2 | Pass | `EntityState.fields`, `PlayerState.fields` with `PlayerState.arrays`, and `UserCommand.fields` are each the one table that writing, reading and the count of changes go through |
| A6.3 | Pass | Plain numbers are put together byte by byte with shifts, or go through `BinaryReader` and `ByteWriter`, which name the order. No memory is reinterpreted |

## Tests

`Scripts/parity.sh` reproduces all thirty pinned captures, three of them new.

| Id | Result | Evidence |
| --- | --- | --- |
| T6.1 | Pass | `MessageTests`: every width from 1 to 32 in bits, and 8, 16 and 32 in plain bytes. `MessageTraceTests` has id's bytes |
| T6.2 | Pass | `MessageTraceTests`: both ways |
| T6.3 | Pass | `MessageTraceTests`: both ways. `StateTests` has the 51 and 48 fields and the limits of the 13-bit form |
| T6.4 | Pass | `ChannelTests`: 300 messages over each of eight bad networks, and the three limits. `ChannelTraceTests` has id's answers |
| T6.5 | Pass | `ChannelTraceTests`, and `ChannelTests` for the last number |
| T6.6 | Pass | `ChannelTraceTests`: every packet is read, and made again from its values |
| T6.7 | Pass | `RetailGameStateTests`: the strings and baselines are id's, and write back to the demo's own bytes |
| T6.8 | Pass | `Protocol71TraceTests`: both ways, with one bit changed in each field of the header |

Where the port departs from id's code on purpose is listed in
[`Reference/DIFFERENCES.md`](../Reference/DIFFERENCES.md).

## Found and fixed

F-2 to F-6 come from a review by a reader who had only the code and id's source. It found no difference on the wire
that wasn't listed, and no packet that stops the engine.

| Id | Check | Finding | Fix |
| --- | --- | --- | --- |
| F-1 | S8 | Nothing noticed which of two failures is thrown, text with a zero inside, the 32nd byte of a key, a five-byte packet, or the number of commands kept | Five tests, or cases in them |
| F-2 | S5 | The server of Phase 7 couldn't tell how much of a message is still to be sent, which sets when the next part goes | `NetworkChannel.unsentByteCount` |
| F-3 | S7 | A message that was too long and had to wait took the last part of the one before with it | Refused at once |
| F-4 | S5 | A command longer than id has room for would have changed the scramble | `ReliableCommands` cuts it as id does |
| F-5 | S8 | One connectionless test gave the server a request to join that wasn't compressed | Taken out; the real one has its own test |
| F-6 | S5 | Two departures weren't listed, and a comment had the wrong length for the shortest code | They are in `DIFFERENCES.md`; the comment is right and has a test |
| F-7 | S1 | The gate failed once in a test with random numbers: a message could end a few bytes over its size, where id writes past its buffer | Such a message has overflowed. The test now has the same numbers in every run, and another tries every byte |

## Carried forward

- id's server works out the delay after a snapshot from its size without the end byte, which `ServerChannel` adds
  itself. Phase 7 has to take the size before.
- Sockets, whole connections with other engines on both protocols, and looking up host names are Phase 15.
