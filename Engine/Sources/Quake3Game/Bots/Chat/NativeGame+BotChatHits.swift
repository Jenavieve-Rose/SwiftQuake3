// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotChat_HitTalking`, `BotChat_HitNoDeath`, `BotChat_HitNoKill`)

import Quake3Foundation

extension NativeGame {
    /// Returns the client that last hurt a bot, if another client did (`lasthurt_client`, as `ai_chat.c` checks
    /// it).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The client, or `nil` for none (0, as id can't tell client 0 from none), the bot itself, or a
    ///   number outside the clients.
    private func chatHurter(_ client: Int) -> Int? {
        let hurter = Int(clients[client].lastHurtClient)
        if hurter == 0 || hurter == client || !(0..<Self.clientLimit).contains(hurter) { return nil }
        return hurter
    }

    /// Has a bot complain at being hit while it typed (`BotChat_HitTalking`, `ai_chat.c`).
    ///
    /// Half the bot's chance applies without `bot_fastchat`. id names the weapon from the hurting client's
    /// number rather than its means of death, so the weapon is usually `[unknown weapon]`; the port keeps that.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatHitTalking(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        guard let hurter = chatHurter(client) else { return false }
        let chance = try chatChance(client, .chatHitTalking)
        if try isTeamPlayOn() { return false }
        if isChatTournament { return false }
        if bots.variables.fastChat.integer == 0, random.fraction() > chance * 0.5 { return false }
        if !(try isValidChatPosition(client)) { return false }
        let name = try clientName(hurter, capacity: Self.chatNameCapacity)
        let weapon = Self.chatWeaponName(forMeansOfDeath: Int32(hurter))
        try botInitialChat(client, type: "hit_talking", variables: [name, weapon])
        recordChat(client, to: .everyone)
        return true
    }

    /// Has a bot chat after being hit and surviving (`BotChat_HitNoDeath`, `ai_chat.c`).
    ///
    /// Not with an enemy in sight or while its enemy shoots; half the bot's chance applies without
    /// `bot_fastchat`.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatHitNoDeath(_ client: Int) throws(EngineError) -> Bool {
        guard let hurter = chatHurter(client) else { return false }
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        let chance = try chatChance(client, .chatHitNoDeath)
        if try isTeamPlayOn() { return false }
        if isChatTournament { return false }
        if bots.variables.fastChat.integer == 0, random.fraction() > chance * 0.5 { return false }
        if !(try isValidChatPosition(client)) { return false }
        if try hasVisibleChatEnemies(client) { return false }
        if try isEntityShooting(try botEntityInformation(bots.states[client].enemy)) { return false }
        let name = try clientName(hurter, capacity: Self.chatNameCapacity)
        let weapon = Self.chatWeaponName(forMeansOfDeath: clients[client].lastHurtMethod)
        try botInitialChat(client, type: "hit_nodeath", variables: [name, weapon])
        recordChat(client, to: .everyone)
        return true
    }

    /// Has a bot chat after hitting an enemy who survived (`BotChat_HitNoKill`, `ai_chat.c`).
    ///
    /// Not with an enemy in sight or while its enemy shoots; half the bot's chance applies without
    /// `bot_fastchat`. The weapon named is the one that last hurt the enemy. id reads the enemy's client without
    /// a check; for an enemy outside the clients the port names `[unknown weapon]`.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatHitNoKill(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        let chance = try chatChance(client, .chatHitNoKill)
        if try isTeamPlayOn() { return false }
        if isChatTournament { return false }
        if bots.variables.fastChat.integer == 0, random.fraction() > chance * 0.5 { return false }
        if !(try isValidChatPosition(client)) { return false }
        if try hasVisibleChatEnemies(client) { return false }
        let enemy = bots.states[client].enemy
        if try isEntityShooting(try botEntityInformation(enemy)) { return false }
        let name = try clientName(enemy, capacity: Self.chatNameCapacity)
        let means = clients.indices.contains(enemy) ? clients[enemy].lastHurtMethod : MethodOfDeath.unknown.rawValue
        try botInitialChat(client, type: "hit_nokill", variables: [name, Self.chatWeaponName(forMeansOfDeath: means)])
        recordChat(client, to: .everyone)
        return true
    }
}
