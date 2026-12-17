// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotCTFSeekGoals`), ui/menudef.h (`VOICECHAT_IHAVEFLAG`, `VOICECHAT_ONFOLLOW`),
// game/bg_public.h (`TEAMTASK_OFFENSE`)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: capture the flag goals

extension NativeGame {
    /// The voice chat of a bot that has just taken the enemy flag (`VOICECHAT_IHAVEFLAG`).
    static let flagTakenVoiceChat = "ihaveflag"

    /// The voice chat of a bot that starts following a teammate (`VOICECHAT_ONFOLLOW`).
    static let followingVoiceChat = "onfollow"

    /// The `teamtask` user information of a bot on offence (`TEAMTASK_OFFENSE`).
    static let offenceTeamTask = 1

    /// How far an escorting bot stays from the flag carrier, in units (`3.5 * 32`, three and a half metres).
    static let escortDistance: Float = 112

    /// How long a bot keeps a decision it made itself before it decides again, in seconds.
    static let ownDecisionTime: Float = 5

    /// Decides what a bot does for its team in capture the flag (`BotCTFSeekGoals`).
    ///
    /// The order of the checks is id's:
    ///
    /// - A bot with the enemy flag rushes home, through the enemy base when it took the flag next to it.
    /// - Otherwise the two flags' states decide: with the enemy flag taken and its own home, a bot follows a visible
    ///   teammate carrying the flag; with its own flag taken, it goes for the enemy flag or its own; with both gone,
    ///   it follows a visible carrier or goes to return its flag.
    /// - With both flags home a bot that waits for a team leader does nothing; one with a team goal keeps it; one
    ///   with a remembered order goes back to it; one with enough aggression picks attack, defence or roaming by
    ///   chance, weighted by its task preference.
    ///
    /// ```swift
    /// try seekCTFGoals(client)
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func seekCTFGoals(_ client: Int) throws(EngineError) {
        if try isCarryingCTFFlag(client) {
            try rushHomeWithFlag(client)
            return
        }
        if bots.states[client].team.longTermGoal == .teamAccompany, !bots.states[client].team.isOrdered {
            let teammate = try botEntityInformation(bots.states[client].team.teammate)
            if try !entityCarriesFlag(teammate) { bots.states[client].team.longTermGoal = nil }
        }
        let team = bots.states[client].team
        let flagStatus =
            try botTeam(client) == .red
            ? team.redFlagStatus * 2 + team.blueFlagStatus : team.blueFlagStatus * 2 + team.redFlagStatus
        switch flagStatus {
        case 1:
            try followFlagCarrierIfDefending(client)
            return
        case 2:
            try chaseStolenFlag(client)
            return
        case 3:
            try recoverWhenBothFlagsAreGone(client)
            return
        default:
            break
        }
        try chooseCTFTask(client)
    }

    /// Starts the run home of a bot that has just taken the enemy flag, or ends a detour once its own flag is back.
    ///
    /// - Parameter client: The bot's client number, which carries a flag.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func rushHomeWithFlag(_ client: Int) throws(EngineError) {
        guard bots.states[client].team.longTermGoal != .rushBase else {
            if bots.states[client].timers.rushBaseAway > bots.floatTime {
                let team = bots.states[client].team
                let status = try botTeam(client) == .red ? team.redFlagStatus : team.blueFlagStatus
                if status == 0 { bots.states[client].timers.rushBaseAway = 0 }
            }
            return
        }
        try refuseOrder(client)
        bots.states[client].team.longTermGoal = .rushBase
        bots.states[client].team.goalTime = bots.floatTime + BotTimes.rushBase
        bots.states[client].timers.rushBaseAway = 0
        bots.states[client].team.decisionMaker = client
        bots.states[client].team.isOrdered = false
        let origin = bots.states[client].origin
        let direction: Vector3
        switch try botTeam(client) {
        case .red: direction = origin - bots.blueFlag.origin
        case .blue: direction = origin - bots.redFlag.origin
        default: direction = Vector3(999, 999, 999)
        }
        if direction.length < 128 {
            _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
        } else {
            bots.states[client].team.alternativeRouteGoal.area = 0
        }
        try setUserInfo(client, key: "teamtask", value: String(Self.offenceTeamTask))
        try voiceChat(client, to: -1, Self.flagTakenVoiceChat)
    }

    /// Makes a bot follow a visible teammate who carries the enemy flag while its own flag is home, unless it
    /// already defends its base or follows that teammate.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func followFlagCarrierIfDefending(_ client: Int) throws(EngineError) {
        guard Float(bots.states[client].team.ownDecisionTime) < bots.floatTime else { return }
        let team = bots.states[client].team
        let isDefendingBase =
            team.longTermGoal == .defendKeyArea
            && (team.goal.number == bots.redFlag.number || team.goal.number == bots.blueFlag.number)
        guard !isDefendingBase else { return }
        let carrier = try teamFlagCarrierVisible(client)
        let current = bots.states[client].team
        if carrier >= 0, current.longTermGoal != .teamAccompany || current.teammate != carrier {
            try followFlagCarrier(client, carrier)
        }
    }

    /// Makes a bot whose flag was taken go for the enemy flag or its own, by chance, unless it already does
    /// something important.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func chaseStolenFlag(_ client: Int) throws(EngineError) {
        guard Float(bots.states[client].team.ownDecisionTime) < bots.floatTime else { return }
        // id looks for a visible enemy carrier here but doesn't use the answer yet ("FIXME: fight enemy flag
        // carrier"); the call stays for its trap calls.
        _ = try enemyFlagCarrierVisible(client)
        let busy: [LongTermGoal] = [.getFlag, .returnFlag, .teamHelp, .teamAccompany, .campOrder, .patrol, .getItem]
        if let goal = bots.states[client].team.longTermGoal, busy.contains(goal) { return }
        try refuseOrder(client)
        bots.states[client].team.decisionMaker = client
        bots.states[client].team.isOrdered = false
        bots.states[client].team.longTermGoal = random.fraction() < 0.5 ? .getFlag : .returnFlag
        bots.states[client].team.messageTime = 0
        bots.states[client].team.goalTime = bots.floatTime + BotTimes.getFlag
        _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
        try setTeamStatus(client)
        bots.states[client].team.ownDecisionTime = Int32(truncating: bots.floatTime + Self.ownDecisionTime)
    }

    /// Makes a bot follow a visible teammate carrying the enemy flag when both flags are gone, or else go to
    /// return its own flag, unless it already does one of the two.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func recoverWhenBothFlagsAreGone(_ client: Int) throws(EngineError) {
        guard Float(bots.states[client].team.ownDecisionTime) < bots.floatTime else { return }
        let goal = bots.states[client].team.longTermGoal
        guard goal != .returnFlag, goal != .teamAccompany else { return }
        let carrier = try teamFlagCarrierVisible(client)
        if carrier >= 0 {
            try followFlagCarrier(client, carrier)
            return
        }
        try refuseOrder(client)
        bots.states[client].team.decisionMaker = client
        bots.states[client].team.isOrdered = false
        bots.states[client].team.messageTime = bots.floatTime + 2 * random.fraction()
        bots.states[client].team.longTermGoal = .returnFlag
        bots.states[client].team.goalTime = bots.floatTime + BotTimes.returnFlag
        _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
        try setTeamStatus(client)
        bots.states[client].team.ownDecisionTime = Int32(truncating: bots.floatTime + Self.ownDecisionTime)
    }

    /// Makes a bot escort a teammate who carries the enemy flag, and tells the teammate.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - carrier: The teammate's client number.
    /// - Throws: `EngineError` when the engine or the library fails.
    private mutating func followFlagCarrier(_ client: Int, _ carrier: Int) throws(EngineError) {
        try refuseOrder(client)
        bots.states[client].team.decisionMaker = client
        bots.states[client].team.isOrdered = false
        bots.states[client].team.teammate = carrier
        bots.states[client].team.teammateVisibleTime = bots.floatTime
        bots.states[client].team.messageTime = 0
        bots.states[client].timers.arrive = 1
        try voiceChat(client, to: carrier, Self.followingVoiceChat)
        bots.states[client].team.goalTime = bots.floatTime + BotTimes.teamAccompany
        bots.states[client].team.longTermGoal = .teamAccompany
        bots.states[client].team.formationDistance = Self.escortDistance
        try setTeamStatus(client)
        bots.states[client].team.ownDecisionTime = Int32(truncating: bots.floatTime + Self.ownDecisionTime)
    }
}
