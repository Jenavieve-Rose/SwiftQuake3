// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/botlib.h, game/be_aas.h, game/be_ai_*.h, game/q_shared.h (the structures' layouts)

/// Where the fields are in each structure that the game module and the bot library pass each other through the
/// module's memory.
///
/// The module is bytecode built by lcc for a 32-bit machine, so its structures have 32-bit x86's layout: four-byte
/// pointers and alignment. `Reference/botlayouts.py` reads the offsets from id's own headers compiled for i386,
/// into the fixture `BotMemoryLayoutTests` checks these constants against. Each structure is an enum of its own,
/// with its size and its fields' byte offsets; the bridge reads and writes the fields through ``VMMemory`` at
/// those offsets.
///
/// ```swift
/// try memory.writeVector(input.viewAngles, at: address.advanced(by: BotMemoryLayout.Input.viewAngles))
/// ```
enum BotMemoryLayout {}
