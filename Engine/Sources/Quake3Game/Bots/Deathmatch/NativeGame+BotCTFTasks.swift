// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotCTFSeekGoals`, the part for both flags at home)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: capture the flag tasks

extension NativeGame {
    /// The long-term goals that count as a team goal a capture the flag bot keeps while both flags are home.
    static let keptCTFGoals: [LongTermGoal] = [
        .teamHelp, .teamAccompany, .defendKeyArea, .getFlag, .rushBase, .returnFlag, .campOrder, .patrol, .getItem,
        .makeLoveUnder, .makeLoveOnTop,
    ]

    /// How much longer a bot with a remembered order keeps its team goal each time it decides, in seconds.
    static let rememberedOrderExtension: Float = 60

    /// The aggression a bot needs to pick its own capture the flag task, on the scale of 0 to 100.
    ///
    /// The scale is `BotAggression`'s.
    static let leastTaskAggression: Float = 50

    /// Picks a capture the flag bot's task while both flags are home, the last part of `BotCTFSeekGoals`.
    ///
    /// A bot waits for its team leader, keeps a team goal, or goes back to a remembered order. Otherwise, once its
    /// own decision and its roaming are over and it has the aggression, it draws a number: below the first limit it
    /// goes for the enemy flag, below the second it defends its own, and above both it roams. The limits are 0.4
    /// and 0.7, or 0.7 and 0.9 for a bot that prefers attack and 0.2 and 0.9 for one that prefers defence.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func chooseCTFTask(_ client: Int) throws(EngineError) {
        if try isBotTeamLeader(client) { return }
        if bots.states[client].team.lastGoalLongTermGoal != nil {
            bots.states[client].team.goalTime += Self.rememberedOrderExtension
        }
        if !bots.states[client].team.isOrdered, bots.states[client].team.lastGoalLongTermGoal != nil {
            bots.states[client].team.longTermGoal = nil
        }
        if let goal = bots.states[client].team.longTermGoal, Self.keptCTFGoals.contains(goal) { return }
        if try setLastOrderedTask(client) { return }
        if Float(bots.states[client].team.ownDecisionTime) > bots.floatTime { return }
        if bots.states[client].timers.ctfRoam > bots.floatTime { return }
        if try aggression(client) < Self.leastTaskAggression { return }
        bots.states[client].team.messageTime = bots.floatTime + 2 * random.fraction()
        let (attackLimit, defendLimit) = Self.ctfTaskLimits(bots.states[client].team.taskPreference)
        let draw = random.fraction()
        let bothFlagsKnown = bots.redFlag.area != 0 && bots.blueFlag.area != 0
        if draw < attackLimit, bothFlagsKnown {
            bots.states[client].team.decisionMaker = client
            bots.states[client].team.isOrdered = false
            bots.states[client].team.longTermGoal = .getFlag
            bots.states[client].team.goalTime = bots.floatTime + BotTimes.getFlag
            _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
            try setTeamStatus(client)
        } else if draw < defendLimit, bothFlagsKnown {
            bots.states[client].team.decisionMaker = client
            bots.states[client].team.isOrdered = false
            bots.states[client].team.goal = try botTeam(client) == .red ? bots.redFlag : bots.blueFlag
            bots.states[client].team.longTermGoal = .defendKeyArea
            bots.states[client].team.goalTime = bots.floatTime + BotTimes.defendKeyArea
            bots.states[client].timers.defendAway = 0
            try setTeamStatus(client)
        } else {
            bots.states[client].team.longTermGoal = nil
            bots.states[client].timers.ctfRoam = bots.floatTime + BotTimes.ctfRoam
            try setTeamStatus(client)
        }
        bots.states[client].team.ownDecisionTime = Int32(truncating: bots.floatTime + Self.ownDecisionTime)
    }

    /// Returns the chances that bound a capture the flag bot's choice of task, by its task preference.
    ///
    /// ```swift
    /// NativeGame.ctfTaskLimits([])  // (0.4, 0.7)
    /// ```
    ///
    /// - Parameter preference: The bot's team task preference.
    /// - Returns: The draw below which the bot attacks, and the draw below which it defends.
    static func ctfTaskLimits(_ preference: TeamTaskPreference) -> (attack: Float, defend: Float) {
        guard !preference.isDisjoint(with: [.attacker, .defender]) else { return (0.4, 0.7) }
        return (preference.contains(.attacker) ? 0.7 : 0.2, 0.9)
    }
}
