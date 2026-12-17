// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_cmd.c (`BotMatch_StartTeamLeaderShip`, `BotMatch_StopTeamLeaderShip`,
// `BotMatch_WhoIsTeamLeader`, `BotMatch_WhatIsMyCommand`, `BotMatch_WhatAreYouDoing`, `BotNearestVisibleItem`,
// `BotMatch_WhereAreYou`, `BotMatch_LeadTheWay`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The items a bot names to say where it is, in id's order (`nearbyitems` of `BotMatch_WhereAreYou`).
    static let landmarkItems = [
        "Shotgun", "Grenade Launcher", "Rocket Launcher", "Plasmagun", "Railgun", "Lightning Gun", "BFG10K",
        "Quad Damage", "Regeneration", "Battle Suit", "Speed", "Invisibility", "Flight", "Armor", "Heavy Armor",
        "Red Flag", "Blue Flag",
    ]

    /// Takes the speaker or a named team mate as a bot's team leader (`BotMatch_StartTeamLeaderShip`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched announcement.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchStartTeamLeadership(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn() else { return }
        if TeamMessage.Subtype(rawValue: match.subtype).contains(.speaker) {
            setTeamLeaderUnterminated(client, try matchedText(match, TeamMessage.Variable.netName))
        } else {
            let leader = try findClient(named: try matchedText(match, TeamMessage.Variable.teammate))
            if leader >= 0 {
                bots.states[client].team.leader = try clientName(leader, capacity: BotState.nameCapacity)
            }
        }
    }

    /// Forgets a bot's team leader when the leader steps down (`BotMatch_StopTeamLeaderShip`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched announcement.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchStopTeamLeadership(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn() else { return }
        let teammateName = try matchedText(match, TeamMessage.Variable.teammate)
        let leader: Int
        if TeamMessage.Subtype(rawValue: match.subtype).contains(.speaker) {
            leader = try findClient(named: try matchedText(match, TeamMessage.Variable.netName))
        } else {
            leader = try findClient(named: teammateName)
        }
        guard leader >= 0 else { return }
        if bots.states[client].team.leader.matchesIgnoringCase(try clientName(leader, capacity: TeamMessage.capacity)) {
            bots.states[client].team.leader = ""
            bots.notLeader[leader] = true
        }
    }

    /// Has a bot that leads its team say so (`BotMatch_WhoIsTeamLeader`, `ai_cmd.c`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchWhoIsTeamLeader(_ client: Int) throws(EngineError) {
        guard try isTeamPlayOn() else { return }
        let botName = try clientName(client, capacity: TeamMessage.capacity)
        if botName.matchesIgnoringCase(bots.states[client].team.leader) {
            try botSayTeam(client, "I'm the team leader\n")
        }
    }

    /// Has a team leader bot give its orders again soon (`BotMatch_WhatIsMyCommand`, `ai_cmd.c`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a name can't be read.
    mutating func matchWhatIsMyCommand(_ client: Int) throws(EngineError) {
        let botName = try clientName(client, capacity: Self.nameCapacity)
        guard botName.matchesIgnoringCase(bots.states[client].team.leader) else { return }
        bots.states[client].team.forceOrders = true
    }

    /// Has a bot tell the speaker what it is doing (`BotMatch_WhatAreYouDoing`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched question.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchWhatAreYouDoing(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isAddressed(to: client, match) else { return }
        let team = bots.states[client].team
        switch team.longTermGoal {
        case .teamHelp:
            let name = try easyClientName(team.teammate, capacity: TeamMessage.capacity)
            try botInitialChat(client, type: "helping", variables: [name])
        case .teamAccompany:
            let name = try easyClientName(team.teammate, capacity: TeamMessage.capacity)
            try botInitialChat(client, type: "accompanying", variables: [name])
        case .defendKeyArea:
            let name = try botGoalName(team.goal.number, capacity: TeamMessage.capacity)
            try botInitialChat(client, type: "defending", variables: [name])
        case .getItem:
            let name = try botGoalName(team.goal.number, capacity: TeamMessage.capacity)
            try botInitialChat(client, type: "gettingitem", variables: [name])
        case .kill:
            let name = try clientName(Int(team.goal.entity), capacity: TeamMessage.capacity)
            try botInitialChat(client, type: "killing", variables: [name])
        case .camp, .campOrder: try botInitialChat(client, type: "camping", variables: [])
        case .patrol: try botInitialChat(client, type: "patrolling", variables: [])
        case .getFlag: try botInitialChat(client, type: "capturingflag", variables: [])
        case .rushBase: try botInitialChat(client, type: "rushingbase", variables: [])
        case .returnFlag: try botInitialChat(client, type: "returningflag", variables: [])
        default: try botInitialChat(client, type: "roaming", variables: [])
        }
        let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        try sayChat(client, to: speaker, .tell)
    }

    /// Returns the distance to the nearest of the level's items with a name that a bot can see, or 999,999
    /// (`BotNearestVisibleItem`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - name: The item's name, compared without regard to case.
    /// - Returns: The distance from the bot's origin, in units.
    /// - Throws: `EngineError` when a library call fails.
    mutating func nearestVisibleItem(_ client: Int, named name: String) throws(EngineError) -> Float {
        var best: Float = 999_999
        var index: Int32 = -1
        let state = bots.states[client]
        while let found = try levelItemGoal(after: index, classname: name) {
            index = found.index
            let goalName = try botGoalName(found.goal.number, capacity: 64)
            if name.matchesIgnoringCase(goalName) {
                let distance = (found.goal.origin - state.origin).length
                if distance < best {
                    let trace = try botTrace(
                        from: state.eye, minimums: .zero, maximums: .zero, to: found.goal.origin, passing: client,
                        mask: Self.teamSightMask)
                    if trace.fraction >= 1 { best = distance }
                }
            }
            guard index > 0 else { break }
        }
        return best
    }

    /// Has a bot tell the speaker which item it is near, and on whose side in capture the flag
    /// (`BotMatch_WhereAreYou`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched question.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchWhereAreYou(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        var best: String?
        var bestDistance: Float = 999_999
        for item in Self.landmarkItems {
            let distance = try nearestVisibleItem(client, named: item)
            if distance < bestDistance {
                bestDistance = distance
                best = item
            }
        }
        guard let best else { return }
        if bots.gameType == GameType.captureTheFlag.rawValue {
            let state = bots.states[client]
            let flags = AASRouteFlags.default.rawValue
            let red = try areaTravelTime(
                from: state.area, origin: state.origin, to: bots.redFlag.area, travelFlags: flags)
            let blue = try areaTravelTime(
                from: state.area, origin: state.origin, to: bots.blueFlag.area, travelFlags: flags)
            let share = Float(red &+ blue) * 0.4
            if Float(red) < share {
                try botInitialChat(client, type: "teamlocation", variables: [best, "red"])
            } else if Float(blue) < share {
                try botInitialChat(client, type: "teamlocation", variables: [best, "blue"])
            } else {
                try botInitialChat(client, type: "location", variables: [best])
            }
        } else {
            try botInitialChat(client, type: "location", variables: [best])
        }
        let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        try sayChat(client, to: speaker, .tell)
    }

    /// Has a bot lead the speaker or a named team mate (`BotMatch_LeadTheWay`, `ai_cmd.c`).
    ///
    /// As in id, whether the bot knows where the team mate is is read from its team goal rather than the lead
    /// goal it just set.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchLeadTheWay(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        var speakerName = ""
        var teammateName = ""
        let led: Int
        let isOther: Bool
        if TeamMessage.Subtype(rawValue: match.subtype).contains(.someone) {
            teammateName = try matchedText(match, TeamMessage.Variable.teammate)
            led = try findClient(named: teammateName)
            if led == client {
                isOther = false
            } else if try !isSameTeam(client, entity: led) {
                return
            } else {
                isOther = true
            }
        } else {
            speakerName = try matchedText(match, TeamMessage.Variable.netName)
            led = try clientNumber(named: speakerName)
            isOther = false
        }
        if led < 0 {
            try botInitialChat(client, type: "whois", variables: [speakerName])
            try sayChat(client, to: client, .team)
            return
        }
        bots.states[client].team.leadGoal = try teamGoal(bots.states[client].team.leadGoal, at: led)
        if bots.states[client].team.goal.entity < 0 {
            if isOther {
                try botInitialChat(client, type: "whereis", variables: [teammateName])
            } else {
                try botInitialChat(client, type: "whereareyou", variables: [speakerName])
            }
            try sayChat(client, to: client, .team)
            return
        }
        let now = bots.floatTime
        bots.states[client].team.leadTeammate = led
        bots.states[client].team.leadTime = now + BotTimes.lead
        bots.states[client].team.leadVisibleTime = 0
        bots.states[client].team.leadMessageTime = -(now + 2 * random.fraction())
    }
}
