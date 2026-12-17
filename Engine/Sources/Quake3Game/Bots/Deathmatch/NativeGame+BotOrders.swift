// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotRememberLastOrderedTask`, `BotSetTeamStatus`, `BotSetLastOrderedTask`,
// `BotRefuseOrder`, `BotCTFRetreatGoals`, `BotTeamGoals`)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: orders and team goals

extension NativeGame {
    /// The voice chat a bot uses to refuse an order (`VOICECHAT_NO`).
    static let refusalVoiceChat = "no"

    /// How long after an order a bot still says no when it gives the order up, in seconds.
    static let orderRefusalWindow: Float = 10

    /// How long a bot keeps a task it goes back to, in seconds (`BotSetLastOrderedTask`).
    static let resumedTaskTime: Float = 300

    /// Remembers the task a bot was ordered to do, so it can go back to it (`BotRememberLastOrderedTask`).
    ///
    /// - Parameter client: The bot's client number; nothing changes unless the bot was ordered.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    mutating func rememberLastOrderedTask(_ client: Int) throws(EngineError) {
        guard bots.states[client].team.isOrdered else { return }
        var team = bots.states[client].team
        team.lastGoalDecisionMaker = Int32(team.decisionMaker)
        team.lastGoalLongTermGoal = team.longTermGoal
        team.lastGoal = team.goal
        team.lastGoalTeammate = Int32(team.teammate)
        bots.states[client].team = team
    }

    /// Tells the other players what a bot does for its team (`BotSetTeamStatus`).
    ///
    /// Only Team Arena's game sets the `teamtask` user information here; in Quake III Arena's game the function is
    /// empty, so this does nothing.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    mutating func setTeamStatus(_ client: Int) throws(EngineError) {}

    /// Goes back to the task a bot was last ordered to do (`BotSetLastOrderedTask`).
    ///
    /// In capture the flag a remembered return of the bot's flag is dropped when the flag is home, and a bot going
    /// back to take the enemy flag picks an alternative route when its own base is nearer than the enemy's.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the bot had a task to go back to; otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func setLastOrderedTask(_ client: Int) throws(EngineError) -> Bool {
        let isCTF = bots.gameType == GameType.captureTheFlag.rawValue
        if isCTF, bots.states[client].team.lastGoalLongTermGoal == .returnFlag {
            let status =
                try botTeam(client) == .red
                ? bots.states[client].team.redFlagStatus : bots.states[client].team.blueFlagStatus
            if status == 0 { bots.states[client].team.lastGoalLongTermGoal = nil }
        }
        guard let task = bots.states[client].team.lastGoalLongTermGoal else { return false }
        var team = bots.states[client].team
        team.decisionMaker = Int(team.lastGoalDecisionMaker)
        team.isOrdered = true
        team.longTermGoal = task
        team.goal = team.lastGoal
        team.teammate = Int(team.lastGoalTeammate)
        team.goalTime = bots.floatTime + Self.resumedTaskTime
        bots.states[client].team = team
        try setTeamStatus(client)
        if isCTF, task == .getFlag {
            let state = bots.states[client]
            let flags = AASRouteFlags.default.rawValue
            let ownBase = try teamFlag(client)
            let enemyBase = try enemyFlag(client)
            let toOwn = try areaTravelTime(from: state.area, origin: state.origin, to: ownBase.area, travelFlags: flags)
            let toEnemy = try areaTravelTime(
                from: state.area, origin: state.origin, to: enemyBase.area, travelFlags: flags)
            if toEnemy > toOwn {
                _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
            }
        }
        return true
    }

    /// Says no to the bot's last order when the bot gives it up soon after it came (`BotRefuseOrder`).
    ///
    /// - Parameter client: The bot's client number; nothing happens unless the bot was ordered in the last
    ///   ``orderRefusalWindow`` seconds.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func refuseOrder(_ client: Int) throws(EngineError) {
        guard bots.states[client].team.isOrdered else { return }
        let orderTime = bots.states[client].team.orderTime
        guard orderTime != 0, orderTime > bots.floatTime - Self.orderRefusalWindow else { return }
        try botAction(client, .negative)
        try voiceChat(client, to: bots.states[client].team.decisionMaker, Self.refusalVoiceChat)
        bots.states[client].team.orderTime = 0
    }

    /// Makes a bot that carries the enemy flag run home (`BotCTFRetreatGoals`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func retreatCTFGoals(_ client: Int) throws(EngineError) {
        guard try isCarryingCTFFlag(client), bots.states[client].team.longTermGoal != .rushBase else { return }
        try refuseOrder(client)
        bots.states[client].team.longTermGoal = .rushBase
        bots.states[client].team.goalTime = bots.floatTime + BotTimes.rushBase
        bots.states[client].timers.rushBaseAway = 0
        bots.states[client].team.decisionMaker = client
        bots.states[client].team.isOrdered = false
        try setTeamStatus(client)
    }

    /// Decides a bot's team goal for the game type, then forgets when the last order came (`BotTeamGoals`).
    ///
    /// Only capture the flag has team goals in Quake III Arena; the order time is cleared in every game type, so a
    /// later change of goal no longer counts as refusing that order.
    ///
    /// ```swift
    /// try teamGoals(client, retreat: false)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - retreat: Whether the bot is retreating from a fight.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func teamGoals(_ client: Int, retreat: Bool) throws(EngineError) {
        if bots.gameType == GameType.captureTheFlag.rawValue {
            if retreat {
                try retreatCTFGoals(client)
            } else {
                try seekCTFGoals(client)
            }
        }
        bots.states[client].team.orderTime = 0
    }
}
