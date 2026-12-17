// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_chat.c (`BotNumActivePlayers`, `BotIsFirstInRankings`, `BotIsLastInRankings`,
// `BotFirstClientInRankings`, `BotLastClientInRankings`, `TIME_BETWEENCHATTING`)

import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The seconds a bot waits after a chat before it starts another (`TIME_BETWEENCHATTING`, `ai_chat.c`).
    static let secondsBetweenChats: Float = 25

    /// The size in bytes of the name buffers of `ai_chat.c`, with their zero byte.
    static let chatNameCapacity = 32

    /// Returns the clients that are playing, in client order: those below `sv_maxclients` whose player
    /// configuration string has a name and whose team isn't the spectators.
    ///
    /// Each of `ai_chat.c`'s ranking functions walks the players this way. id reads `sv_maxclients` once into a
    /// static; the variable is latched, so reading it each time gives the same number.
    ///
    /// - Returns: The client numbers.
    /// - Throws: `EngineError` when the engine fails.
    private func chatActivePlayers() throws(EngineError) -> [Int] {
        let limit = min(Int(services.variableInteger("sv_maxclients")), Self.clientLimit)
        var players: [Int] = []
        for client in 0..<max(limit, 0) {
            let information = try services.configurationString(at: GameConfigurationStrings.players + client)
            if information.isEmpty || Self.value(of: "n", in: information).isEmpty { continue }
            if QVMLibrary.integer(from: Self.value(of: "t", in: information)) == Team.spectator.rawValue { continue }
            players.append(client)
        }
        return players
    }

    /// Returns the scores of the playing clients, in client order, as `ai_chat.c` reads them.
    ///
    /// id reads each player's state into one local `playerState_t`, and `BotAI_GetClientState` leaves it as it
    /// was for a slot without a client; so such a slot repeats the score before it (0 for the first).
    ///
    /// - Returns: Each playing client and its score.
    /// - Throws: `EngineError` when the engine fails.
    private func chatPlayerScores() throws(EngineError) -> [(client: Int, score: Int32)] {
        var state = PlayerState()
        return try chatActivePlayers().map { client in
            if let current = botClientState(client) { state = current }
            return (client, state.persistent[PersistentStatistic.score.rawValue])
        }
    }

    /// Returns the number of clients playing, spectators left out (`BotNumActivePlayers`, `ai_chat.c`).
    ///
    /// - Returns: The number.
    /// - Throws: `EngineError` when the engine fails.
    func chatActivePlayerCount() throws(EngineError) -> Int {
        try chatActivePlayers().count
    }

    /// Returns `true` if no playing client has a higher score than a bot (`BotIsFirstInRankings`, `ai_chat.c`);
    /// otherwise, `false`.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot leads, ties included.
    /// - Throws: `EngineError` when the engine fails.
    func isFirstInChatRankings(_ client: Int) throws(EngineError) -> Bool {
        let score = bots.states[client].currentPlayerState.persistent[PersistentStatistic.score.rawValue]
        return Self.isFirst(score: score, among: try chatPlayerScores().map(\.score))
    }

    /// Returns `true` if no playing client has a lower score than a bot (`BotIsLastInRankings`, `ai_chat.c`);
    /// otherwise, `false`.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the bot trails, ties included.
    /// - Throws: `EngineError` when the engine fails.
    func isLastInChatRankings(_ client: Int) throws(EngineError) -> Bool {
        let score = bots.states[client].currentPlayerState.persistent[PersistentStatistic.score.rawValue]
        return Self.isLast(score: score, among: try chatPlayerScores().map(\.score))
    }

    /// Returns the simple name of the playing client with the highest score (`BotFirstClientInRankings`,
    /// `ai_chat.c`).
    ///
    /// - Returns: The name, cut to 31 bytes.
    /// - Throws: `EngineError` when the engine or a later chunk's call fails.
    func firstClientInChatRankings() throws(EngineError) -> String {
        let client = Self.firstRanked(try chatPlayerScores())
        return try easyClientName(client, capacity: Self.chatNameCapacity)
    }

    /// Returns the simple name of the playing client with the lowest score (`BotLastClientInRankings`,
    /// `ai_chat.c`).
    ///
    /// - Returns: The name, cut to 31 bytes.
    /// - Throws: `EngineError` when the engine or a later chunk's call fails.
    func lastClientInChatRankings() throws(EngineError) -> String {
        let client = Self.lastRanked(try chatPlayerScores())
        return try easyClientName(client, capacity: Self.chatNameCapacity)
    }

    /// Returns `true` if no score in `scores` is higher than `score`; otherwise, `false`.
    ///
    /// ```swift
    /// NativeGame.isFirst(score: 5, among: [5, 3])  // true
    /// ```
    ///
    /// - Parameters:
    ///   - score: The bot's score.
    ///   - scores: The playing clients' scores, the bot's own among them.
    /// - Returns: Whether `score` is the highest, ties included.
    static func isFirst(score: Int32, among scores: [Int32]) -> Bool {
        !scores.contains { score < $0 }
    }

    /// Returns `true` if no score in `scores` is lower than `score`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - score: The bot's score.
    ///   - scores: The playing clients' scores, the bot's own among them.
    /// - Returns: Whether `score` is the lowest, ties included.
    static func isLast(score: Int32, among scores: [Int32]) -> Bool {
        !scores.contains { score > $0 }
    }

    /// Returns the first client with the highest score above −999,999, or client 0 when there is none.
    ///
    /// ```swift
    /// NativeGame.firstRanked([(2, 4), (5, 9), (7, 9)])  // 5
    /// ```
    ///
    /// - Parameter scores: The playing clients and their scores, in client order.
    /// - Returns: The client number.
    static func firstRanked(_ scores: [(client: Int, score: Int32)]) -> Int {
        var best: (client: Int, score: Int32) = (0, -999_999)
        for entry in scores where entry.score > best.score { best = entry }
        return best.client
    }

    /// Returns the first client with the lowest score below 999,999, or client 0 when there is none.
    ///
    /// - Parameter scores: The playing clients and their scores, in client order.
    /// - Returns: The client number.
    static func lastRanked(_ scores: [(client: Int, score: Int32)]) -> Int {
        var worst: (client: Int, score: Int32) = (0, 999_999)
        for entry in scores where entry.score < worst.score { worst = entry }
        return worst.client
    }
}
