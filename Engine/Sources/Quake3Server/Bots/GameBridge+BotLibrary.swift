// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_*` cases)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

/// The game module's calls of the bot library, numbered 200 and up (`SV_GameSystemCalls`, `sv_game.c`).
extension GameBridge {
    /// Carries out one of the bot library's calls.
    ///
    /// Each family's switch has no default, so a call without a handler doesn't compile (test T14.7). Every call
    /// is answered.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its words.
    ///   - machine: The module, which waits for the answer and which the library's import reaches.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for an error id's engine
    ///   reports.
    func performBotLibraryCall(
        _ call: BotLibraryCall, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let words = BotCallArguments(call, arguments)
        switch call {
        case .core(let call): return try performCoreCall(call, words, in: &machine)
        case .script(let call): return try performScriptCall(call, words, in: &machine)
        case .navigation(let call): return try performNavigationCall(call, words, in: &machine)
        case .action(let call): return try performActionCall(call, words, in: &machine)
        case .intelligence(let call): return try performIntelligenceCall(call, words, in: &machine)
        }
    }
}
