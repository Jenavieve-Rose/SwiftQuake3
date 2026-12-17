// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`BotUpdateInput`, `BotChangeViewAngles`, the delta-angle loops of `BotAI`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Adds a bot's delta angles to its view angles, or takes them off (the loops of `BotAI` and
    /// `BotUpdateInput`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - sign: 1 to add the delta angles, -1 to take them off.
    mutating func addDeltaAngles(_ client: Int, sign: Float) {
        let delta = bots.states[client].currentPlayerState.deltaAngles
        for axis in 0..<3 {
            let change = Float(delta[axis]) * GameMath.degreesPerShort
            let angle = bots.states[client].viewAngles[axis]
            bots.states[client].viewAngles[axis] = GameMath.normalized360(sign > 0 ? angle + change : angle - change)
        }
    }

    /// Turns a bot's view, then makes its user command from the input of its last AI frame (`BotUpdateInput`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - time: The server's time, in milliseconds.
    ///   - elapsed: The milliseconds since the last server frame.
    /// - Throws: `EngineError` when the library or a later chunk's call fails.
    mutating func updateBotInput(_ client: Int, time: Int32, elapsed: Int32) throws(EngineError) {
        addDeltaAngles(client, sign: 1)
        try changeBotViewAngles(client, thinkTime: Float(elapsed) / 1000)
        var input = try botInput(client, thinkTime: Float(time) / 1000)
        if input.actions.contains(.respawn),
            CommandButtons(rawValue: bots.states[client].lastUserCommand.buttons).contains(.attack)
        {
            input.actions.remove([.respawn, .attack])
        }
        let delta = bots.states[client].currentPlayerState.deltaAngles
        bots.states[client].lastUserCommand = BotInputConversion.userCommand(
            from: &input, deltaAngles: delta, time: time)
        addDeltaAngles(client, sign: -1)
    }

    /// Turns a bot's view towards its ideal angles, as fast as its character allows against an enemy, and hands
    /// the angles to the elementary actions (`BotChangeViewAngles`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - thinkTime: The time to turn for, in seconds.
    /// - Throws: `EngineError` when the library fails.
    mutating func changeBotViewAngles(_ client: Int, thinkTime: Float) throws(EngineError) {
        var factor = BotInputConversion.idleViewFactor
        var maximumChange = BotInputConversion.idleMaximumChange
        if bots.states[client].enemy >= 0 {
            let character = bots.states[client].character
            factor = try boundedCharacteristicFloat(character, .viewFactor, minimum: 0.01, maximum: 1)
            maximumChange = try boundedCharacteristicFloat(character, .viewMaximumChange, minimum: 1, maximum: 1800)
        }
        var view = BotView(
            angles: bots.states[client].viewAngles, ideal: bots.states[client].idealViewAngles,
            speeds: bots.states[client].viewAngleSpeed)
        BotInputConversion.changeView(
            &view, factor: factor, maximumChange: maximumChange, isChallenge: bots.variables.challenge.integer != 0,
            thinkTime: thinkTime)
        bots.states[client].viewAngles = view.angles
        bots.states[client].idealViewAngles = view.ideal
        bots.states[client].viewAngleSpeed = view.speeds
        try botView(bots.states[client].client, angles: view.angles)
    }
}
