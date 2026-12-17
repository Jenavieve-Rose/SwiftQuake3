// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_cmd.c (`BotMatch_HelpAccompany`, `BotMatch_DefendKeyArea`, `BotMatch_GetItem`,
// `BotMatch_Camp`, `BotMatch_Patrol`, `BotMatch_GetFlag`, `BotMatch_RushBase`, `BotMatch_ReturnFlag`,
// `BotMatch_Kill`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Has a bot help or go with the team mate an order names (`BotMatch_HelpAccompany`, `ai_cmd.c`).
    ///
    /// The team mate is the speaker ("me") or a player found by name. The bot goes to where the area awareness
    /// system last saw the team mate, or to the item the order says the team mate is near; when it knows neither,
    /// it asks where the team mate is.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchHelpAccompany(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let teammateName = try matchedText(match, TeamMessage.Variable.teammate)
        var speakerName = ""
        let helped: Int
        let isOther: Bool
        if let found = try findBotMatch(teammateName, contexts: TeamMessage.Context.teammate.rawValue),
            found.type == TeamMessage.Kind.me.rawValue
        {
            speakerName = try matchedText(match, TeamMessage.Variable.netName)
            helped = try clientNumber(named: speakerName)
            isOther = false
        } else {
            helped = try findClient(named: teammateName)
            if helped == client {
                isOther = false
            } else if try !isSameTeam(client, entity: helped) {
                return
            } else {
                isOther = true
            }
        }
        if helped < 0 {
            try botInitialChat(client, type: "whois", variables: [isOther ? teammateName : speakerName])
            try sayChat(client, to: try clientNumber(named: speakerName), .tell)
            return
        }
        guard helped != client else { return }
        var goal = try teamGoal(bots.states[client].team.goal, at: helped)
        if goal.entity < 0, TeamMessage.Subtype(rawValue: match.subtype).contains(.nearItem) {
            let item = try matchedText(match, TeamMessage.Variable.item)
            let found = try messageTeamGoal(client, named: item, into: &goal)
            bots.states[client].team.goal = goal
            guard found else { return }
        }
        bots.states[client].team.goal = goal
        if goal.entity < 0 {
            if isOther {
                try botInitialChat(client, type: "whereis", variables: [teammateName])
            } else {
                try botInitialChat(client, type: "whereareyou", variables: [speakerName])
            }
            // id names an unset buffer here when the team mate isn't the speaker; a team chat ignores the target.
            try sayChat(client, to: client, .team)
            return
        }
        bots.states[client].team.teammate = helped
        let decisionMaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        let now = bots.floatTime
        bots.states[client].team.teammateVisibleTime = now
        let isHelp = match.type == TeamMessage.Kind.help.rawValue
        let time = try matchedTime(match)
        let duration = isHelp ? BotTimes.teamHelp : BotTimes.teamAccompany
        let order: LongTermGoal = isHelp ? .teamHelp : .teamAccompany
        obeyOrder(client, from: decisionMaker, order, until: time != 0 ? time : now + duration)
        guard !isHelp else { return }
        bots.states[client].team.formationDistance = 3.5 * 32
        bots.states[client].timers.arrive = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot defend the key area an order names (`BotMatch_DefendKeyArea`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchDefendKeyArea(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        guard try takeMessageTeamGoal(client, named: matchedText(match, TeamMessage.Variable.keyArea)) else { return }
        let decisionMaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        let time = try matchedTime(match)
        obeyOrder(
            client, from: decisionMaker, .defendKeyArea,
            until: time != 0 ? time : bots.floatTime + BotTimes.defendKeyArea)
        bots.states[client].timers.defendAway = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot get the item an order names (`BotMatch_GetItem`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchGetItem(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        guard try takeMessageTeamGoal(client, named: matchedText(match, TeamMessage.Variable.item)) else { return }
        let decisionMaker = try teammate(named: try matchedText(match, TeamMessage.Variable.netName), of: client)
        obeyOrder(client, from: decisionMaker, .getItem, until: bots.floatTime + BotTimes.getItem)
        try setTeamStatus(client)
    }

    /// Has a bot camp where it stands, where the speaker stands, or at a key area (`BotMatch_Camp`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchCamp(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let speakerName = try matchedText(match, TeamMessage.Variable.netName)
        let speaker = try findClient(named: speakerName)
        if speaker < 0 {
            try botInitialChat(client, type: "whois", variables: [speakerName])
            try sayChat(client, to: client, .team)
            return
        }
        let keyArea = try matchedText(match, TeamMessage.Variable.keyArea)
        let subtype = TeamMessage.Subtype(rawValue: match.subtype)
        var goal = bots.states[client].team.goal
        if subtype.contains(.there) {
            // Camp where the bot stands.
            let state = bots.states[client]
            goal.entity = Int32(state.entity)
            goal.area = state.area
            goal.origin = state.origin
            goal.mins = Vector3(-8, -8, -8)
            goal.maxs = Vector3(8, 8, 8)
            bots.states[client].team.goal = goal
        } else if subtype.contains(.here) {
            guard speaker != client else { return }
            goal = try teamGoal(goal, at: speaker)
            bots.states[client].team.goal = goal
            if goal.entity < 0 {
                try botInitialChat(client, type: "whereareyou", variables: [speakerName])
                try sayChat(client, to: try clientNumber(named: speakerName), .tell)
                return
            }
        } else {
            guard try takeMessageTeamGoal(client, named: keyArea) else { return }
        }
        let time = try matchedTime(match)
        obeyOrder(client, from: speaker, .campOrder, until: time != 0 ? time : bots.floatTime + BotTimes.camp)
        bots.states[client].timers.arrive = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot patrol the key areas an order lists (`BotMatch_Patrol`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchPatrol(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        guard try takePatrolWaypoints(client, match) else { return }
        let decisionMaker = try findClient(named: try matchedText(match, TeamMessage.Variable.netName))
        let time = try matchedTime(match)
        obeyOrder(client, from: decisionMaker, .patrol, until: time != 0 ? time : bots.floatTime + BotTimes.patrol)
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Returns `true` if the level is capture the flag and the bot library found both flags; otherwise, `false`.
    var hasCaptureTheFlagGoals: Bool {
        bots.gameType == GameType.captureTheFlag.rawValue && bots.redFlag.area != 0 && bots.blueFlag.area != 0
    }

    /// Has a bot get the enemy flag, along an alternative route (`BotMatch_GetFlag`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchGetFlag(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard hasCaptureTheFlagGoals, try isAddressed(to: client, match) else { return }
        let decisionMaker = try findClient(named: try matchedText(match, TeamMessage.Variable.netName))
        obeyOrder(client, from: decisionMaker, .getFlag, until: bots.floatTime + BotTimes.getFlag)
        _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot rush to its base (`BotMatch_RushBase`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchRushBase(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard hasCaptureTheFlagGoals, try isAddressed(to: client, match) else { return }
        let decisionMaker = try findClient(named: try matchedText(match, TeamMessage.Variable.netName))
        obeyOrder(client, from: decisionMaker, .rushBase, until: bots.floatTime + BotTimes.rushBase)
        bots.states[client].timers.rushBaseAway = 0
        try setTeamStatus(client)
    }

    /// Has a bot go after its team's flag to return it (`BotMatch_ReturnFlag`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchReturnFlag(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard bots.gameType == GameType.captureTheFlag.rawValue, try isAddressed(to: client, match) else { return }
        let decisionMaker = try findClient(named: try matchedText(match, TeamMessage.Variable.netName))
        obeyOrder(client, from: decisionMaker, .returnFlag, until: bots.floatTime + BotTimes.returnFlag)
        bots.states[client].timers.rushBaseAway = 0
        try setTeamStatus(client)
    }

    /// Has a bot hunt the enemy an order names (`BotMatch_Kill`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchKill(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let enemyName = try matchedText(match, TeamMessage.Variable.enemy)
        let enemy = try findEnemy(named: enemyName, of: client)
        if enemy < 0 {
            try botInitialChat(client, type: "whois", variables: [enemyName])
            let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
            try sayChat(client, to: speaker, .tell)
            return
        }
        let now = bots.floatTime
        bots.states[client].team.goal.entity = Int32(enemy)
        bots.states[client].team.messageTime = now + 2 * random.fraction()
        bots.states[client].team.longTermGoal = .kill
        bots.states[client].team.goalTime = now + BotTimes.killSomeone
        try setTeamStatus(client)
    }
}
