// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotChat_EnterGame`, `BotChat_ExitGame`, `BotChat_StartLevel`, `BotChat_EndLevel`,
// `BotChat_Random`)

import Quake3Foundation

extension NativeGame {
    /// The text id gives a chat's variables that the chat has no value for.
    static let invalidChatVariable = "[invalid var]"

    /// Has a bot greet the others as it enters the game (`BotChat_EnterGame`, `ai_chat.c`).
    ///
    /// No chat in team games or tournaments, with `bot_nochat`, within 25 seconds of the last, with nobody else
    /// playing, or somewhere unsafe; without `bot_fastchat` the bot chats only as often as its character says.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatEnterGame(_ client: Int) throws(EngineError) -> Bool {
        try chatGameEntry(client, type: "game_enter", checksPosition: true)
    }

    /// Chooses what a bot says as it leaves the game, and returns whether it says anything (`BotChat_ExitGame`,
    /// `ai_chat.c`).
    ///
    /// The same rules as ``chatEnterGame(_:)``, but wherever the bot stands.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if a chat is ready to enter; otherwise, `false`.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatExitGame(_ client: Int) throws(EngineError) -> Bool {
        try chatGameEntry(client, type: "game_exit", checksPosition: false)
    }

    /// Chooses a `game_enter` or `game_exit` chat, the body `BotChat_EnterGame` and `BotChat_ExitGame` share.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - type: The chat's type.
    ///   - checksPosition: Whether the bot must stand somewhere ``isValidChatPosition(_:)`` allows.
    /// - Returns: Whether the bot chose a line.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    private mutating func chatGameEntry(_ client: Int, type: String, checksPosition: Bool) throws(EngineError)
        -> Bool
    {
        if bots.variables.noChat.integer != 0 || isTooSoonToChat(client) { return false }
        if try isTeamPlayOn() { return false }
        if isChatTournament { return false }
        let chance = try chatChance(client, .chatEnterExitGame)
        if bots.variables.fastChat.integer == 0, random.fraction() > chance { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        if checksPosition, !(try isValidChatPosition(client)) { return false }
        let variables = [
            try easyClientName(client, capacity: Self.chatNameCapacity), try randomChatOpponentName(client),
            Self.invalidChatVariable, Self.invalidChatVariable, chatMapTitle(),
        ]
        try botInitialChat(client, type: type, variables: variables)
        recordChat(client, to: .everyone)
        return true
    }

    /// Has a bot chat as a level starts (`BotChat_StartLevel`, `ai_chat.c`).
    ///
    /// In a team game the bot taunts by voice instead and doesn't wait.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatStartLevel(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 { return false }
        if try isBotObserver(client) { return false }
        if isTooSoonToChat(client) { return false }
        if try isTeamPlayOn() {
            try botCommand(client, "vtaunt")
            return false
        }
        if isChatTournament { return false }
        let chance = try chatChance(client, .chatStartEndLevel)
        if bots.variables.fastChat.integer == 0, random.fraction() > chance { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        try botInitialChat(
            client, type: "level_start", variables: [try easyClientName(client, capacity: Self.chatNameCapacity)])
        recordChat(client, to: .everyone)
        return true
    }

    /// Has a bot chat about the result as a level ends (`BotChat_EndLevel`, `ai_chat.c`).
    ///
    /// The leader gloats (`level_end_victory`), the last complains (`level_end_lose`), the others talk
    /// (`level_end`). In a team game the leader taunts by voice instead, and every bot waits as if it chatted,
    /// though its chat time doesn't change.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatEndLevel(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 { return false }
        if try isBotObserver(client) { return false }
        if isTooSoonToChat(client) { return false }
        if try isTeamPlayOn() {
            if try isFirstInChatRankings(client) { try botCommand(client, "vtaunt") }
            return true
        }
        if isChatTournament { return false }
        let chance = try chatChance(client, .chatStartEndLevel)
        if bots.variables.fastChat.integer == 0, random.fraction() > chance { return false }
        if try chatActivePlayerCount() <= 1 { return false }
        let name = try easyClientName(client, capacity: Self.chatNameCapacity)
        if try isFirstInChatRankings(client) {
            let variables = [
                name, try randomChatOpponentName(client), Self.invalidChatVariable,
                try lastClientInChatRankings(), chatMapTitle(),
            ]
            try botInitialChat(client, type: "level_end_victory", variables: variables)
        } else if try isLastInChatRankings(client) {
            let variables = [
                name, try randomChatOpponentName(client), try firstClientInChatRankings(),
                Self.invalidChatVariable, chatMapTitle(),
            ]
            try botInitialChat(client, type: "level_end_lose", variables: variables)
        } else {
            let variables = [
                name, try randomChatOpponentName(client), try firstClientInChatRankings(),
                try lastClientInChatRankings(), chatMapTitle(),
            ]
            try botInitialChat(client, type: "level_end", variables: variables)
        }
        recordChat(client, to: .everyone)
        return true
    }

    /// Has a bot say something at random now and then (`BotChat_Random`, `ai_chat.c`).
    ///
    /// Not while it helps or accompanies a teammate or rushes the base. The chance grows with the bot's think
    /// time; without `bot_fastchat` its character's chance and a further one in four also apply. In a team game
    /// the bot taunts by voice instead and doesn't wait.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot chose a line, which it then types.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatRandom(_ client: Int) throws(EngineError) -> Bool {
        if bots.variables.noChat.integer != 0 { return false }
        if try isBotObserver(client) { return false }
        if isTooSoonToChat(client) || isChatTournament { return false }
        switch bots.states[client].team.longTermGoal {
        case .teamHelp, .teamAccompany, .rushBase: return false
        default: break
        }
        let chance = try chatChance(client, .chatRandom)
        if random.fraction() > bots.states[client].thinkTime * 0.1 { return false }
        if bots.variables.fastChat.integer == 0 {
            if random.fraction() > chance { return false }
            if random.fraction() > 0.25 { return false }
        }
        if try chatActivePlayerCount() <= 1 { return false }
        if !(try isValidChatPosition(client)) { return false }
        if try hasVisibleChatEnemies(client) { return false }
        let victim = bots.states[client].lastKilledPlayer
        let name =
            victim == client
            ? try randomChatOpponentName(client) : try easyClientName(victim, capacity: Self.chatNameCapacity)
        if try isTeamPlayOn() {
            try botCommand(client, "vtaunt")
            return false
        }
        let isMiscellaneous = random.fraction() < (try chatChance(client, .chatMiscellaneous))
        try botInitialChat(
            client, type: isMiscellaneous ? "random_misc" : "random_insult",
            variables: try randomChatVariables(client, name: name))
        recordChat(client, to: .everyone)
        return true
    }

    /// Returns the variables of a `random_misc` or `random_insult` chat, worked out in id's order.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - name: The name of the player the bot last killed, or of a random opponent.
    /// - Returns: A random opponent, `name`, two unused variables, the map and a random weapon.
    /// - Throws: `EngineError` when the engine or a later chunk's call fails.
    mutating func randomChatVariables(_ client: Int, name: String) throws(EngineError) -> [String] {
        let opponent = try randomChatOpponentName(client)
        return [
            opponent, name, Self.invalidChatVariable, Self.invalidChatVariable, chatMapTitle(),
            Self.randomChatWeaponName(using: &random),
        ]
    }
}
