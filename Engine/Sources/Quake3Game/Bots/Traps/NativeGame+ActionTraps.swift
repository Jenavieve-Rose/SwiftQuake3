// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the `trap_EA_*` calls the game's bot AI makes)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Has a bot say something to everyone (`trap_EA_Say`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - text: What it says.
    /// - Throws: `EngineError` when the library is already in use or the command fails.
    mutating func botSay(_ client: Int, _ text: String) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.actions.say(client: Int32(client), text, in: world)
        }
    }

    /// Has a bot say something to its team (`trap_EA_SayTeam`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - text: What it says.
    /// - Throws: `EngineError` when the library is already in use or the command fails.
    mutating func botSayTeam(_ client: Int, _ text: String) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.actions.sayTeam(client: Int32(client), text, in: world)
        }
    }

    /// Has a bot send a client command, such as `team red` (`trap_EA_Command`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - command: The command.
    /// - Throws: `EngineError` when the library is already in use or the command fails.
    mutating func botCommand(_ client: Int, _ command: String) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.actions.command(client: Int32(client), command, in: world)
        }
    }

    /// Adds actions to a bot's input for this frame (`trap_EA_Action`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - actions: The actions.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botAction(_ client: Int, _ actions: BotActions) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.actions.action(client: Int32(client), actions)
        }
    }

    /// Has a bot gesture (`trap_EA_Gesture`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botGesture(_ client: Int) throws(EngineError) { try botAction(client, .gesture) }

    /// Has a bot show the talk balloon (`trap_EA_Talk`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botTalk(_ client: Int) throws(EngineError) { try botAction(client, .talk) }

    /// Has a bot fire (`trap_EA_Attack`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botAttack(_ client: Int) throws(EngineError) { try botAction(client, .attack) }

    /// Has a bot use its holdable item (`trap_EA_Use`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botUse(_ client: Int) throws(EngineError) { try botAction(client, .use) }

    /// Has a bot press to respawn (`trap_EA_Respawn`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botRespawn(_ client: Int) throws(EngineError) { try botAction(client, .respawn) }

    /// Has a bot crouch (`trap_EA_Crouch`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botCrouch(_ client: Int) throws(EngineError) { try botAction(client, .crouch) }

    /// Sets the weapon a bot holds (`trap_EA_SelectWeapon`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - weapon: The weapon's number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botSelectWeapon(_ client: Int, _ weapon: Int32) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.actions.selectWeapon(client: Int32(client), weapon)
        }
    }

    /// Sets the angles a bot looks at (`trap_EA_View`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - angles: The view angles, in degrees.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botView(_ client: Int, angles: Vector3) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.actions.view(client: Int32(client), angles: angles)
        }
    }

    /// Returns a bot's input for the frame, with its think time set (`trap_EA_GetInput`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - thinkTime: The server's time, in seconds, which id passes as the think time.
    /// - Returns: The input.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botInput(_ client: Int, thinkTime: Float) throws(EngineError) -> BotInput {
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.actions.input(of: Int32(client), thinkTime: thinkTime)
        }
    }

    /// Clears a bot's input for a new AI frame, keeping a jump of the last (`trap_EA_ResetInput`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotInput(_ client: Int) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.actions.resetInput(of: Int32(client))
        }
    }
}
