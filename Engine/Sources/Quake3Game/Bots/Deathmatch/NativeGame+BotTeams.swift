// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotSetUserInfo`, `BotCTFCarryingFlag`, `BotTeam`, `BotOppositeTeam`, `BotEnemyFlag`,
// `BotTeamFlag`, `BotPointAreaNum`, `BotSynonymContext`, `TeamPlayIsOn`, `BotSameTeam`), game/syn.h (`CONTEXT_*`)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: teams

extension NativeGame {
    /// The synonym contexts every bot uses: normal words, nearby items and names
    /// (`CONTEXT_NORMAL|CONTEXT_NEARBYITEM|CONTEXT_NAMES`).
    static let baseSynonymContexts: UInt32 = 1 | 2 | 1024

    /// The synonym context of a bot on the red team in capture the flag (`CONTEXT_CTFREDTEAM`).
    static let redTeamSynonymContext: UInt32 = 4

    /// The synonym context of a bot on the blue team in capture the flag (`CONTEXT_CTFBLUETEAM`).
    static let blueTeamSynonymContext: UInt32 = 8

    /// Sets one key of a bot's user information and lets the game read it again (`BotSetUserInfo`).
    ///
    /// ```swift
    /// try setUserInfo(client, key: "teamtask", value: "1")
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - key: The key.
    ///   - value: The value; an info string that would grow too long keeps its old value after id's print.
    /// - Throws: `EngineError` when the engine or the game fails.
    mutating func setUserInfo(_ client: Int, key: String, value: String) throws(EngineError) {
        var information = try InfoString(try services.userInfo(of: client))
        setInformation(&information, key, value)
        try services.setUserInfo(information.text, of: client)
        try userInfoChanged(client: client)
    }

    /// Returns `true` if a bot carries a flag in capture the flag; otherwise, `false` (`BotCTFCarryingFlag`).
    ///
    /// id returns which flag; every caller only asks whether there is one.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` in capture the flag when the bot's inventory holds the red or blue flag; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isCarryingCTFFlag(_ client: Int) throws(EngineError) -> Bool {
        guard bots.gameType == GameType.captureTheFlag.rawValue else { return false }
        let inventory = bots.states[client].inventory
        return inventory[BotInventory.redFlag] > 0 || inventory[BotInventory.blueFlag] > 0
    }

    /// Returns a bot's team as its configuration string gives it (`BotTeam`).
    ///
    /// ```swift
    /// let flag = try botTeam(client) == .red ? bots.blueFlag : bots.redFlag
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Red or blue, or free for any other team or a number outside the clients.
    /// - Throws: `EngineError` when the engine fails.
    func botTeam(_ client: Int) throws(EngineError) -> Team {
        guard (0..<Self.clientLimit).contains(client) else { return .free }
        let team = QVMLibrary.integer(from: Self.value(of: "t", in: try botPlayerInformation(client)))
        if team == Team.red.rawValue { return .red }
        if team == Team.blue.rawValue { return .blue }
        return .free
    }

    /// Returns the team a bot plays against (`BotOppositeTeam`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Blue for a red bot, red for a blue bot, free otherwise.
    /// - Throws: `EngineError` when the engine fails.
    func oppositeTeam(_ client: Int) throws(EngineError) -> Team {
        switch try botTeam(client) {
        case .red: return .blue
        case .blue: return .red
        default: return .free
        }
    }

    /// Returns the goal of the flag a bot must take (`BotEnemyFlag`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The blue flag for a red bot, the red flag for any other.
    /// - Throws: `EngineError` when the engine fails.
    func enemyFlag(_ client: Int) throws(EngineError) -> BotGoal {
        try botTeam(client) == .red ? bots.blueFlag : bots.redFlag
    }

    /// Returns the goal of a bot's own flag (`BotTeamFlag`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The red flag for a red bot, the blue flag for any other.
    /// - Throws: `EngineError` when the engine fails.
    func teamFlag(_ client: Int) throws(EngineError) -> BotGoal {
        try botTeam(client) == .red ? bots.redFlag : bots.blueFlag
    }

    /// Returns the area a point is in, or the first area a short line up from it crosses (`BotPointAreaNum`).
    ///
    /// A point on the floor can be just outside every area; id then traces 10 units up.
    ///
    /// - Parameter origin: The point, in world units.
    /// - Returns: The area's number, or 0 when neither finds one.
    /// - Throws: `EngineError` when the library fails.
    mutating func botPointArea(_ origin: Vector3) throws(EngineError) -> Int32 {
        let area = try pointAreaNumber(origin)
        if area != 0 { return area }
        var end = origin
        end.z += 10
        return try traceAreas(from: origin, to: end, capacity: 10).areas.first ?? 0
    }

    /// Returns the synonym contexts a bot's chat uses (`BotSynonymContext`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: ``baseSynonymContexts``, with the team's context added in capture the flag.
    /// - Throws: `EngineError` when the engine fails.
    func synonymContext(_ client: Int) throws(EngineError) -> UInt32 {
        var contexts = Self.baseSynonymContexts
        if bots.gameType == GameType.captureTheFlag.rawValue {
            contexts |= try botTeam(client) == .red ? Self.redTeamSynonymContext : Self.blueTeamSynonymContext
        }
        return contexts
    }

    /// Returns `true` if the game is a team game; otherwise, `false` (`TeamPlayIsOn`).
    ///
    /// - Returns: `true` for team deathmatch and capture the flag; otherwise, `false`.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    func isTeamPlayOn() throws(EngineError) -> Bool {
        bots.gameType >= GameType.team.rawValue
    }

    /// Returns `true` if a player is on a bot's team in a team game; otherwise, `false` (`BotSameTeam`).
    ///
    /// The comparison is of the `t` keys of the two players' configuration strings, so two spectators match too.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - entity: The other player's number.
    /// - Returns: `true` in a team game when both numbers are clients with the same team; otherwise, `false`.
    /// - Throws: `EngineError` when the engine fails.
    func isSameTeam(_ client: Int, entity: Int) throws(EngineError) -> Bool {
        guard (0..<Self.clientLimit).contains(client), (0..<Self.clientLimit).contains(entity) else { return false }
        guard bots.gameType >= GameType.team.rawValue else { return false }
        let first = QVMLibrary.integer(from: Self.value(of: "t", in: try botPlayerInformation(client)))
        let second = QVMLibrary.integer(from: Self.value(of: "t", in: try botPlayerInformation(entity)))
        return first == second
    }
}
