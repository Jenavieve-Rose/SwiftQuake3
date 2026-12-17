// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotVisibleEnemies`, `BotValidChatPosition`, `BotChatTime`, and the checks every
// `BotChat_*` repeats)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The bot inventory's powerup slots, any of which stops a bot starting a chat (`INVENTORY_QUAD`,
    /// `INVENTORY_HASTE`, `INVENTORY_INVISIBILITY`, `INVENTORY_REGEN` and `INVENTORY_FLIGHT`, `inv.h`).
    private static let chatPowerupSlots = [35, 37, 38, 39, 40]

    /// Returns `true` if a bot chatted too lately to chat again; otherwise, `false`.
    ///
    /// Every `BotChat_*` asks this as `bs->lastchat_time > FloatTime() - TIME_BETWEENCHATTING`.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether fewer than 25 seconds have passed since the bot's last chat.
    func isTooSoonToChat(_ client: Int) -> Bool {
        bots.states[client].timers.lastChat > bots.floatTime - Self.secondsBetweenChats
    }

    /// A Boolean value that indicates whether the match is a tournament, where bots don't chat.
    var isChatTournament: Bool { bots.gameType == GameType.tournament.rawValue }

    /// Returns a bot's chance for a chat characteristic, from 0 to 1 (`trap_Characteristic_BFloat`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - characteristic: The characteristic, such as ``BotCharacteristic/chatKill``.
    /// - Returns: The chance.
    /// - Throws: `EngineError` when the library fails.
    mutating func chatChance(_ client: Int, _ characteristic: BotCharacteristic) throws(EngineError) -> Float {
        try boundedCharacteristicFloat(bots.states[client].character, characteristic, minimum: 0, maximum: 1)
    }

    /// Records that a bot has chosen a chat: its time, and whom it goes to.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - destination: Whom the chat goes to (`bs->chatto`), or `nil` to leave it as it was.
    mutating func recordChat(_ client: Int, to destination: BotChatDestination?) {
        bots.states[client].timers.lastChat = bots.floatTime
        if let destination { bots.states[client].chatTo = destination.rawValue }
    }

    /// Returns `true` if a bot can see an enemy (`BotVisibleEnemies`, `ai_chat.c`); otherwise, `false`.
    ///
    /// Dead players, the bot itself, its team, and invisible players who aren't shooting don't count. The bot
    /// sees all round, a field of vision of 360 degrees.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether an enemy is in sight.
    /// - Throws: `EngineError` when the library or a later chunk's call fails.
    mutating func hasVisibleChatEnemies(_ client: Int) throws(EngineError) -> Bool {
        let bot = bots.states[client]
        for other in 0..<Self.clientLimit where other != client {
            let information = try botEntityInformation(other)
            if !information.isValid { continue }
            if try isEntityDead(information) || Int(information.number) == bot.entity { continue }
            if try isEntityInvisible(information), !(try isEntityShooting(information)) { continue }
            if try isSameTeam(client, entity: other) { continue }
            let visibility = try entityVisibility(
                viewer: bot.entity, eye: bot.eye, viewAngles: bot.viewAngles, fieldOfView: 360, entity: other)
            if visibility > 0 { return true }
        }
        return false
    }

    /// Returns `true` if a bot stands somewhere safe to stop and chat (`BotValidChatPosition`, `ai_chat.c`);
    /// otherwise, `false`.
    ///
    /// A dead bot can always chat. A living one can't while it has a powerup, while lava or slime is 24 units
    /// below its origin, while water is 32 units above it, or unless a crouching box dropped from 1 unit above
    /// it to 10 units below lands on the world.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot may start a chat here.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func isValidChatPosition(_ client: Int) throws(EngineError) -> Bool {
        if try isBotDead(client) { return true }
        let bot = bots.states[client]
        if Self.chatPowerupSlots.contains(where: { bot.inventory[$0] != 0 }) { return false }
        let passing = Int32(bot.entity)
        var point = bot.origin
        point.z -= 24
        if !(try services.contents(at: point, passing: passing, in: &self)).isDisjoint(with: [.lava, .slime]) {
            return false
        }
        point = bot.origin
        point.z += 32
        if !(try services.contents(at: point, passing: passing, in: &self)).isDisjoint(with: .liquid) { return false }
        var start = bot.origin
        var end = bot.origin
        start.z += 1
        end.z -= 10
        let box = try presenceBoundingBox(AASPresence.crouch.rawValue)
        let trace = try botTrace(
            from: start, minimums: box.mins, maximums: box.maxs, to: end, passing: client,
            mask: Int32(bitPattern: ContentFlags.solid.rawValue))
        return Int(trace.entity) == Self.worldEntity
    }

    /// Returns how long a bot takes to type its line (`BotChatTime`, `ai_chat.c`).
    ///
    /// id reads the bot's typing speed and then returns 2 whatever it is: its sum by length is commented out.
    /// The read stays, as it is a call into the library.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The time in seconds, always 2.
    /// - Throws: `EngineError` when the library fails.
    mutating func chatTime(_ client: Int) throws(EngineError) -> Float {
        _ = try boundedCharacteristicInteger(
            bots.states[client].character, .chatCharactersPerMinute, minimum: 1, maximum: 4000)
        return 2
    }
}
