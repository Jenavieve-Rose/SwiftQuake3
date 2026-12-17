// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_bot.c (`SV_BotFrame`)

import Quake3Foundation

extension GameServer {
    /// Lets the game module's bots think, when bots are on and there is a module (`SV_BotFrame`).
    ///
    /// `bot_enable` counts as it was when the level's game started: the variable is latched.
    ///
    /// ```swift
    /// try runBotFrame(time: time &+ bridge.timeResidual)
    /// ```
    ///
    /// - Parameter time: The server's time in milliseconds, which the module's `BOTAI_START_FRAME` gets.
    /// - Throws: `EngineError` when the module fails.
    mutating func runBotFrame(time: Int32) throws(EngineError) {
        guard bridge.bots.isEnabled, game != nil else { return }
        _ = try withGame { game throws(EngineError) in try game.startBotFrame(time: time) }
    }
}
