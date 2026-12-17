// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_cmd.c (`BotMatch_TaskPreference`, `BotMatch_CTF`, `BotMatch_JoinSubteam`,
// `BotMatch_LeaveSubteam`, `BotMatch_WhichTeam`, `BotMatch_CheckPoint`, `BotMatch_FormationSpace`,
// `BotMatch_Dismiss`, `BotMatch_Suicide`, `BotMatch_EnterGame`, `BotMatch_NewLeader`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The contents a checkpoint's line of sight and an item's visibility are traced through
    /// (`CONTENTS_SOLID|CONTENTS_PLAYERCLIP`).
    static let teamSightMask: Int32 = 0x1 | 0x1_0000

    /// Has a team leader bot remember the task a team mate prefers, and say so (`BotMatch_TaskPreference`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched chat.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchTaskPreference(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        let botName = try clientName(client, capacity: Self.nameCapacity)
        guard botName.matchesIgnoringCase(bots.states[client].team.leader) else { return }
        let mate = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        guard mate >= 0 else { return }
        var preference = try teammateTaskPreference(client, teammate: mate)
        switch TeamMessage.Subtype(rawValue: match.subtype) {
        case .defender:
            preference.remove(.attacker)
            preference.insert(.defender)
        case .attacker:
            preference.remove(.defender)
            preference.insert(.attacker)
        case .roamer: preference.subtract([.attacker, .defender])
        default: break
        }
        try setTeammateTaskPreference(client, teammate: mate, preference: preference)
        let mateName = try easyClientName(mate, capacity: TeamMessage.capacity)
        try botInitialChat(client, type: "keepinmind", variables: [mateName])
        try sayChat(client, to: mate, .tell)
        try voiceChatOnly(client, to: mate, VoiceChat.yes)
        try botAction(client, .affirmative)
    }

    /// Has a bot note who took, captured or returned a flag (`BotMatch_CTF`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched announcement.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchCaptureTheFlag(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard bots.gameType == GameType.captureTheFlag.rawValue else { return }
        let flag = try matchedText(match, TeamMessage.Variable.flag, capacity: 128)
        let subtype = TeamMessage.Subtype(rawValue: match.subtype)
        let isRed = flag.matchesIgnoringCase("red")
        if subtype.contains(.gotFlag) {
            if isRed {
                bots.states[client].team.redFlagStatus = 1
            } else {
                bots.states[client].team.blueFlagStatus = 1
            }
            // The carrier is a team mate when the flag is the enemy's.
            if try botTeam(client) == (isRed ? .blue : .red) {
                let carrierName = try matchedText(match, TeamMessage.Variable.netName, capacity: Self.nameCapacity)
                bots.states[client].team.flagCarrier = try clientNumber(named: carrierName)
            }
            bots.states[client].team.hasFlagStatusChanged = true
            bots.states[client].team.lastFlagCaptureTime = bots.floatTime
        } else if subtype.contains(.capturedFlag) {
            bots.states[client].team.redFlagStatus = 0
            bots.states[client].team.blueFlagStatus = 0
            bots.states[client].team.flagCarrier = 0
            bots.states[client].team.hasFlagStatusChanged = true
        } else if subtype.contains(.returnedFlag) {
            if isRed {
                bots.states[client].team.redFlagStatus = 0
            } else {
                bots.states[client].team.blueFlagStatus = 0
            }
            bots.states[client].team.hasFlagStatusChanged = true
        }
    }

    /// Has a bot join the sub-team an order names (`BotMatch_JoinSubteam`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchJoinSubteam(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let subteam = try matchedText(match, TeamMessage.Variable.teamName)
        bots.states[client].team.subteam = Self.truncated(subteam, to: 32)
        let speakerName = try matchedText(match, TeamMessage.Variable.netName)
        try botInitialChat(client, type: "joinedteam", variables: [subteam])
        try sayChat(client, to: try clientNumber(named: speakerName), .tell)
    }

    /// Has a bot leave its sub-team (`BotMatch_LeaveSubteam`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchLeaveSubteam(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let subteam = bots.states[client].team.subteam
        if !subteam.isEmpty {
            try botInitialChat(client, type: "leftteam", variables: [subteam])
            let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
            try sayChat(client, to: speaker, .tell)
        }
        bots.states[client].team.subteam = ""
    }

    /// Has a bot tell its team which sub-team it is in (`BotMatch_WhichTeam`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched question.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchWhichTeam(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let subteam = bots.states[client].team.subteam
        if subteam.isEmpty {
            try botInitialChat(client, type: "noteam", variables: [])
        } else {
            try botInitialChat(client, type: "inteam", variables: [subteam])
        }
        try sayChat(client, to: client, .team)
    }

    /// Has a bot remember a named point, replacing one of the same name (`BotMatch_CheckPoint`, `ai_cmd.c`).
    ///
    /// Every bot that hears the chat remembers the point; only those it is addressed to answer.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched chat.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchCheckpoint(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn() else { return }
        let positionText = try matchedText(match, TeamMessage.Variable.position)
        let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        let numbers = QVMLibrary.floats(from: positionText, count: 3)
        var position = Vector3(numbers[0], numbers[1], numbers[2])
        position.z += 0.5
        let area = try botPointArea(position)
        guard area != 0 else {
            if try isAddressed(to: client, match) {
                try botInitialChat(client, type: "checkpoint_invalid", variables: [])
                try sayChat(client, to: speaker, .tell)
            }
            return
        }
        let name = try matchedText(match, TeamMessage.Variable.name)
        var checkpoints = bots.states[client].team.checkpoints
        if let index = try Self.waypointIndex(named: name, in: checkpoints) {
            checkpoints.remove(at: index)
            bots.waypoints.giveBack(1)
        }
        bots.states[client].team.checkpoints = checkpoints
        // id writes through a null pointer when the pool is empty; the port keeps the other checkpoints.
        guard let checkpoint = try createWaypoint(named: name, origin: position, area: area) else { return }
        bots.states[client].team.checkpoints.insert(checkpoint, at: 0)
        guard try isAddressed(to: client, match) else { return }
        let origin = checkpoint.goal.origin
        let text = formatted(
            capacity: TeamMessage.capacity, "%1.0f %1.0f %1.0f", .float(origin.x), .float(origin.y), .float(origin.z))
        try botInitialChat(client, type: "checkpoint_confirm", variables: [checkpoint.name, text])
        try sayChat(client, to: speaker, .tell)
    }

    /// Sets the space a bot keeps from the team mate it goes with, in metres or feet (`BotMatch_FormationSpace`).
    ///
    /// A space under 48 units or over 500 becomes 100.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchFormationSpace(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let number = QVMLibrary.float(from: try matchedText(match, TeamMessage.Variable.number))
        // lcc folds `0.3048 * 32` in double before the multiplication by the number.
        let unit = TeamMessage.Subtype(rawValue: match.subtype).contains(.feet) ? Float(0.3048 * 32.0) : 32
        var space = unit * number
        if space < 48 || space > 500 { space = 100 }
        bots.states[client].team.formationDistance = space
    }

    /// Has a bot drop its orders and say so (`BotMatch_Dismiss`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchDismiss(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        bots.states[client].team.decisionMaker = speaker
        bots.states[client].team.longTermGoal = nil
        bots.states[client].team.leadTime = 0
        bots.states[client].team.lastGoalLongTermGoal = nil
        try botInitialChat(client, type: "dismissed", variables: [])
        try sayChat(client, to: speaker, .tell)
    }

    /// Has a bot kill itself on a team mate's order (`BotMatch_Suicide`, `ai_cmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched order.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchSuicide(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        guard try isTeamPlayOn(), try isAddressed(to: client, match) else { return }
        try botCommand(client, "kill")
        let speaker = try clientNumber(named: try matchedText(match, TeamMessage.Variable.netName))
        try voiceChat(client, to: speaker, VoiceChat.taunt)
        try botAction(client, .affirmative)
    }

    /// Lets a player who entered the game be chosen as team leader again (`BotMatch_EnterGame`, `ai_cmd.c`).
    ///
    /// - Parameter match: The matched announcement.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchEnterGame(_ match: BotMessageMatch) throws(EngineError) {
        let playerName = try matchedText(match, TeamMessage.Variable.netName, capacity: Self.nameCapacity)
        let player = try findClient(named: playerName)
        if player >= 0 { bots.notLeader[player] = false }
    }

    /// Takes a team mate who announced themself as leader as a bot's team leader (`BotMatch_NewLeader`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - match: The matched announcement.
    /// - Throws: `EngineError` when a library call fails.
    mutating func matchNewLeader(_ client: Int, _ match: BotMessageMatch) throws(EngineError) {
        let leaderName = try matchedText(match, TeamMessage.Variable.netName, capacity: Self.nameCapacity)
        let leader = try findClient(named: leaderName)
        guard try isSameTeam(client, entity: leader) else { return }
        bots.states[client].team.leader = Self.truncated(leaderName, to: BotState.nameCapacity)
    }
}
