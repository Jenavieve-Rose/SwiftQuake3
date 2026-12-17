// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotChatTest`)

import Quake3Foundation

/// How `BotChatTest` fills the variables of one kind of chat (`ai_chat.c`).
///
/// The test says every chat of every type once; some types work their variables out again for each line,
/// drawing random opponents and weapons as they go, and the others repeat the names read before them.
///
/// ```swift
/// try sayEveryChat(client, type: "level_start", .levelStart)
/// ```
private enum ChatTestVariables {
    /// The bot, a random opponent, two unused variables and the map, as `game_enter` and `game_exit` take them.
    case gameEntry

    /// The bot's own name, as `level_start` takes it.
    case levelStart

    /// The bot, a random opponent, the leader, the last and the map, as the `level_end` chats take them.
    case levelEnd

    /// Texts read once before the type's chats.
    case fixed([String])

    /// A random opponent, a name, two unused variables, the map and a random weapon, as `random_misc` and
    /// `random_insult` take them.
    case random(String)
}

extension NativeGame {
    /// Says every initial chat of a bot once, for `bot_testichat` (`BotChatTest`, `ai_chat.c`).
    ///
    /// Each line goes to everyone as soon as it's chosen. The death chats name the bot's last killer, the kill
    /// chats its last victim, and the hit chats the client that last hurt it, with id's weapon from that
    /// client's number.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    mutating func chatTest(_ client: Int) throws(EngineError) {
        for type in ["game_enter", "game_exit"] { try sayEveryChat(client, type: type, .gameEntry) }
        try sayEveryChat(client, type: "level_start", .levelStart)
        for type in ["level_end_victory", "level_end_lose", "level_end"] {
            try sayEveryChat(client, type: type, .levelEnd)
        }
        let state = bots.states[client]
        var name = try easyClientName(state.lastKilledBy, capacity: Self.chatNameCapacity)
        for type in ["death_drown", "death_slime", "death_lava", "death_cratered", "death_suicide", "death_telefrag"] {
            try sayEveryChat(client, type: type, .fixed([name]))
        }
        let deathWeapon = Self.chatWeaponName(forMeansOfDeath: state.deathType)
        for type in ["death_gauntlet", "death_rail", "death_bfg", "death_insult", "death_praise"] {
            try sayEveryChat(client, type: type, .fixed([name, deathWeapon]))
        }
        name = try easyClientName(state.lastKilledPlayer, capacity: Self.chatNameCapacity)
        for type in ["kill_gauntlet", "kill_rail", "kill_telefrag", "kill_insult", "kill_praise", "enemy_suicide"] {
            try sayEveryChat(client, type: type, .fixed([name]))
        }
        let hurter = clients[client].lastHurtClient
        name = try clientName(Int(hurter), capacity: Self.chatNameCapacity)
        let hurtWeapon = Self.chatWeaponName(forMeansOfDeath: hurter)
        for type in ["hit_talking", "hit_nodeath", "hit_nokill"] {
            try sayEveryChat(client, type: type, .fixed([name, hurtWeapon]))
        }
        name =
            state.lastKilledPlayer == client
            ? try randomChatOpponentName(client)
            : try easyClientName(state.lastKilledPlayer, capacity: Self.chatNameCapacity)
        for type in ["random_misc", "random_insult"] { try sayEveryChat(client, type: type, .random(name)) }
    }

    /// Chooses and says, to everyone, as many chats of a type as the bot has, working out their variables for
    /// each.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - type: The chat's type.
    ///   - recipe: How to fill the chat's variables.
    /// - Throws: `EngineError` when the engine, the library or a later chunk's call fails.
    private mutating func sayEveryChat(_ client: Int, type: String, _ recipe: ChatTestVariables) throws(EngineError) {
        let chatState = bots.states[client].chatState
        let count = try botInitialChatCount(chatState, type: type)
        for _ in 0..<max(count, 0) {
            try botInitialChat(client, type: type, variables: try chatTestVariables(client, recipe))
            try enterBotChat(chatState, client: 0, to: .everyone)
        }
    }

    /// Returns the variables of one test chat, worked out in id's order.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - recipe: How to fill the chat's variables.
    /// - Returns: The variables.
    /// - Throws: `EngineError` when the engine or a later chunk's call fails.
    private mutating func chatTestVariables(_ client: Int, _ recipe: ChatTestVariables) throws(EngineError)
        -> [String]
    {
        switch recipe {
        case .gameEntry:
            return [
                try easyClientName(client, capacity: Self.chatNameCapacity), try randomChatOpponentName(client),
                Self.invalidChatVariable, Self.invalidChatVariable, chatMapTitle(),
            ]
        case .levelStart:
            return [try easyClientName(client, capacity: Self.chatNameCapacity)]
        case .levelEnd:
            return [
                try easyClientName(client, capacity: Self.chatNameCapacity), try randomChatOpponentName(client),
                try firstClientInChatRankings(), try lastClientInChatRankings(), chatMapTitle(),
            ]
        case .fixed(let variables):
            return variables
        case .random(let name):
            return try randomChatVariables(client, name: name)
        }
    }
}
