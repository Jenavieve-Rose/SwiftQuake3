// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotChat_Death`, `BotChat_Kill`, `BotChat_EnemySuicide`)

import Quake3Foundation

extension NativeGame {
    /// Has a bot chat about how it died (`BotChat_Death`, `ai_chat.c`).
    ///
    /// A bot killed by a teammate tells its team. Otherwise it blames the world for drowning, slime, lava, a
    /// fall or a suicide, names a telefragger, and for anything else comments on the gauntlet, railgun or BFG
    /// half the time, or insults or praises its killer as its character says. In a team game it taunts by voice
    /// instead, and waits without its chat time changing.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatDeath(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        let chance = try chatChance(client, .chatDeath)
        if isChatTournament { return false }
        if bots.variables.fastChat.integer == 0, random.fraction() > chance { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        let killer = bots.states[client].lastKilledBy
        let name =
            (0..<Self.clientLimit).contains(killer)
            ? try easyClientName(killer, capacity: Self.chatNameCapacity) : "[world]"
        if try isTeamPlayOn(), try isSameTeam(client, entity: killer) {
            if killer == client { return false }
            try botInitialChat(client, type: "death_teammate", variables: [name])
            bots.states[client].chatTo = BotChatDestination.team.rawValue
        } else {
            if try isTeamPlayOn() {
                try botCommand(client, "vtaunt")
                return true
            }
            try chooseDeathChat(client, killer: name)
            bots.states[client].chatTo = BotChatDestination.everyone.rawValue
        }
        recordChat(client, to: nil)
        return true
    }

    /// Chooses a bot's chat about a death that wasn't a teammate's doing: the chain of `BotChat_Death` after its
    /// team checks.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - killer: The killer's simple name, or `[world]`.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    private mutating func chooseDeathChat(_ client: Int, killer: String) throws(EngineError) {
        let means = bots.states[client].deathType
        let method = MethodOfDeath(rawValue: means)
        let worldChat: String? =
            switch method {
            case .water: "death_drown"
            case .slime: "death_slime"
            case .lava: "death_lava"
            case .falling: "death_cratered"
            default: nil
            }
        if let worldChat {
            try botInitialChat(client, type: worldChat, variables: [try randomChatOpponentName(client)])
            return
        }
        let suicides: [MethodOfDeath] = [.crush, .suicide, .targetLaser, .triggerHurt, .unknown]
        if bots.states[client].isSuicide || method.map(suicides.contains) == true {
            try botInitialChat(client, type: "death_suicide", variables: [try randomChatOpponentName(client)])
            return
        }
        if method == .telefrag {
            try botInitialChat(client, type: "death_telefrag", variables: [killer])
            return
        }
        let variables = [killer, Self.chatWeaponName(forMeansOfDeath: means)]
        let signatures: [MethodOfDeath] = [.gauntlet, .railgun, .bfg, .bfgSplash]
        if method.map(signatures.contains) == true, random.fraction() < 0.5 {
            let type =
                switch method {
                case .gauntlet: "death_gauntlet"
                case .railgun: "death_rail"
                default: "death_bfg"
                }
            try botInitialChat(client, type: type, variables: variables)
        } else if random.fraction() < (try chatChance(client, .chatInsult)) {
            try botInitialChat(client, type: "death_insult", variables: variables)
        } else {
            try botInitialChat(client, type: "death_praise", variables: variables)
        }
    }

    /// Has a bot chat about a kill (`BotChat_Kill`, `ai_chat.c`).
    ///
    /// Not after killing itself, with nobody else playing, somewhere unsafe, or with an enemy in sight. A bot
    /// that killed a teammate apologises to its team; otherwise it comments on a gauntlet, railgun or telefrag
    /// kill, or insults or praises its victim. In a team game it taunts by voice instead and doesn't wait.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatKill(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        let chance = try chatChance(client, .chatKill)
        if isChatTournament { return false }
        if bots.variables.fastChat.integer == 0, random.fraction() > chance { return false }
        let victim = bots.states[client].lastKilledPlayer
        if victim == client { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        if !(try isValidChatPosition(client)) { return false }
        if try hasVisibleChatEnemies(client) { return false }
        let name = try easyClientName(victim, capacity: Self.chatNameCapacity)
        // id sets the destination before the team checks, so a team game's taunt leaves it set.
        bots.states[client].chatTo = BotChatDestination.everyone.rawValue
        if try isTeamPlayOn(), try isSameTeam(client, entity: victim) {
            try botInitialChat(client, type: "kill_teammate", variables: [name])
            bots.states[client].chatTo = BotChatDestination.team.rawValue
        } else {
            if try isTeamPlayOn() {
                try botCommand(client, "vtaunt")
                return false
            }
            let type: String
            switch MethodOfDeath(rawValue: bots.states[client].enemyDeathType) {
            case .gauntlet: type = "kill_gauntlet"
            case .railgun: type = "kill_rail"
            case .telefrag: type = "kill_telefrag"
            default: type = random.fraction() < (try chatChance(client, .chatInsult)) ? "kill_insult" : "kill_praise"
            }
            try botInitialChat(client, type: type, variables: [name])
        }
        recordChat(client, to: nil)
        return true
    }

    /// Has a bot chat about an enemy who killed itself (`BotChat_EnemySuicide`, `ai_chat.c`).
    ///
    /// The bot reads its kill chance, and keeps quiet in team games and tournaments, somewhere unsafe, or with
    /// an enemy in sight.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatEnemySuicide(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        let chance = try chatChance(client, .chatKill)
        if try isTeamPlayOn() { return false }
        if isChatTournament { return false }
        if bots.variables.fastChat.integer == 0, random.fraction() > chance { return false }
        if !(try isValidChatPosition(client)) { return false }
        if try hasVisibleChatEnemies(client) { return false }
        let enemy = bots.states[client].enemy
        let name = enemy >= 0 ? try easyClientName(enemy, capacity: Self.chatNameCapacity) : ""
        try botInitialChat(client, type: "enemy_suicide", variables: [name])
        recordChat(client, to: .everyone)
        return true
    }
}
