// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_vcmd.c (`BotVoiceChatCommand`, `BotVoiceChat_*`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Acts on a voice chat sent to a bot (`BotVoiceChatCommand`, `ai_vcmd.c`).
    ///
    /// The chat's arguments are whether it is voice only, the speaker's client number, a colour, and the voice
    /// chat's name, which is the rest of the text. Only a team mate's chat to the team or to the bot counts.
    ///
    /// The retail game sends voice chats only in Team Arena, so 1.32b's `BotAI` never calls it; Phase 17 does.
    ///
    /// ```swift
    /// let obeyed = try voiceChatCommand(client, mode: ChatMode.tell.rawValue, "0 3 1 followme")
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mode: Whom the chat was said to, a `SAY_*` number.
    ///   - text: The chat's arguments.
    /// - Returns: `true` if the bot acted on it; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func voiceChatCommand(_ client: Int, mode: Int32, _ text: String) throws(EngineError) -> Bool {
        guard try isTeamPlayOn() else { return false }
        // Voice chats to everyone are ignored.
        guard mode != ChatMode.all.rawValue else { return false }
        let arguments = Self.voiceChatArguments(text)
        guard try isSameTeam(client, entity: Int(arguments.speaker)) else { return false }
        guard let command = VoiceCommand(named: arguments.name) else { return false }
        try obeyVoiceCommand(command, client, from: Int(arguments.speaker), mode: mode)
        return true
    }

    /// Returns the speaker and the voice chat's name from a voice chat's arguments, as `BotVoiceChatCommand` splits
    /// them.
    ///
    /// The text is cut to a chat's buffer, the first three words are read with `atoi`, and the name is all that
    /// follows the third word's spaces, trailing spaces included.
    ///
    /// ```swift
    /// NativeGame.voiceChatArguments("0 3 1 followme")  // (speaker: 3, name: "followme")
    /// ```
    ///
    /// - Parameter text: The chat's arguments.
    /// - Returns: The speaker's client number and the voice chat's name.
    static func voiceChatArguments(_ text: String) -> (speaker: Int32, name: String) {
        let bytes = Array(truncated(text, to: TeamMessage.capacity).gameBytes.prefix { $0 != 0 })
        var index = 0
        var words: [String] = []
        for _ in 0..<3 {
            let start = index
            while index < bytes.count, !bytes[index].isGameWhitespace { index += 1 }
            words.append(String(gameBytes: bytes[start..<index]))
            while index < bytes.count, bytes[index].isGameWhitespace { index += 1 }
        }
        return (QVMLibrary.integer(from: words[1]), String(gameBytes: bytes[index...]))
    }

    /// Runs a voice order's handler (an entry of `voiceCommands`, `ai_vcmd.c`).
    ///
    /// - Parameters:
    ///   - command: The order.
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    ///   - mode: How the chat was sent (`SAY_*`).
    /// - Throws: `EngineError` when a library call fails.
    private mutating func obeyVoiceCommand(_ command: VoiceCommand, _ client: Int, from speaker: Int, mode: Int32)
        throws(EngineError)
    {
        switch command {
        case .getFlag: try voiceChatGetFlag(client, from: speaker)
        case .offense: try voiceChatOffense(client, from: speaker)
        case .defend, .defendFlag: try voiceChatDefend(client, from: speaker, mode: mode)
        case .patrol: try voiceChatPatrol(client, from: speaker)
        case .camp: try voiceChatCamp(client, from: speaker)
        case .followMe: try voiceChatFollowMe(client, from: speaker)
        case .followFlagCarrier:
            let carrier = try teamFlagCarrier(client)
            if carrier >= 0 { try voiceChatFollowMe(client, from: carrier) }
        case .returnFlag: try voiceChatReturnFlag(client, from: speaker)
        case .startLeader:
            bots.states[client].team.leader = try clientName(speaker, capacity: BotState.nameCapacity)
        case .stopLeader:
            let name = try clientName(speaker, capacity: TeamMessage.capacity)
            if bots.states[client].team.leader.matchesIgnoringCase(name) {
                bots.states[client].team.leader = ""
                bots.notLeader[speaker] = true
            }
        case .whoIsLeader: try voiceChatWhoIsLeader(client)
        case .wantOnDefense: try voiceChatWantTask(client, from: speaker, .defender)
        case .wantOnOffense: try voiceChatWantTask(client, from: speaker, .attacker)
        }
    }

    /// Has a bot get the enemy flag, along an alternative route (`BotVoiceChat_GetFlag`, `ai_vcmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatGetFlag(_ client: Int, from speaker: Int) throws(EngineError) {
        guard hasCaptureTheFlagGoals else { return }
        obeyOrder(client, from: speaker, .getFlag, until: bots.floatTime + BotTimes.getFlag)
        _ = try takeAlternateRouteGoal(client, base: try oppositeTeam(client).rawValue)
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot get the enemy flag in capture the flag, or attack the enemy base (`BotVoiceChat_Offense`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatOffense(_ client: Int, from speaker: Int) throws(EngineError) {
        guard bots.gameType != GameType.captureTheFlag.rawValue else {
            try voiceChatGetFlag(client, from: speaker)
            return
        }
        obeyOrder(client, from: speaker, .attackEnemyBase, until: bots.floatTime + BotTimes.attackEnemyBase)
        bots.states[client].timers.attackAway = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot obey a voice order to defend its base (`BotVoiceChat_Defend`, `ai_vcmd.c`).
    ///
    /// Only capture the flag has a base to defend in Quake III Arena: the bot's own flag.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    ///   - mode: How the chat was sent (`SAY_*`).
    /// - Throws: `EngineError` when a library call fails.
    mutating func voiceChatDefend(_ client: Int, from speaker: Int, mode: Int32) throws(EngineError) {
        guard bots.gameType == GameType.captureTheFlag.rawValue else { return }
        switch try botTeam(client) {
        case .red: bots.states[client].team.goal = bots.redFlag
        case .blue: bots.states[client].team.goal = bots.blueFlag
        default: return
        }
        obeyOrder(client, from: speaker, .defendKeyArea, until: bots.floatTime + BotTimes.defendKeyArea)
        bots.states[client].timers.defendAway = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot drop its orders and roam (`BotVoiceChat_Patrol`, `ai_vcmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatPatrol(_ client: Int, from speaker: Int) throws(EngineError) {
        bots.states[client].team.decisionMaker = speaker
        bots.states[client].team.longTermGoal = nil
        bots.states[client].team.leadTime = 0
        bots.states[client].team.lastGoalLongTermGoal = nil
        try botInitialChat(client, type: "dismissed", variables: [])
        try sayChat(client, to: speaker, .tell)
        try voiceChatOnly(client, to: -1, VoiceChat.onPatrol)
        try setTeamStatus(client)
    }

    /// Moves a bot's team goal to the speaker, and says it can't find the speaker when it can't
    /// (the first lines of `BotVoiceChat_Camp` and `BotVoiceChat_FollowMe`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The speaker's client number.
    /// - Returns: `true` if the bot knows where the speaker is; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func aimTeamGoal(_ client: Int, at speaker: Int) throws(EngineError) -> Bool {
        bots.states[client].team.goal = try teamGoal(bots.states[client].team.goal, at: speaker)
        guard bots.states[client].team.goal.entity < 0 else { return true }
        let name = try easyClientName(speaker, capacity: Self.nameCapacity)
        try botInitialChat(client, type: "whereareyou", variables: [name])
        try sayChat(client, to: speaker, .tell)
        return false
    }

    /// Has a bot camp where the speaker is (`BotVoiceChat_Camp`, `ai_vcmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatCamp(_ client: Int, from speaker: Int) throws(EngineError) {
        guard try aimTeamGoal(client, at: speaker) else { return }
        obeyOrder(client, from: speaker, .campOrder, until: bots.floatTime + BotTimes.camp)
        bots.states[client].team.teammate = speaker
        bots.states[client].timers.arrive = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot follow the speaker (`BotVoiceChat_FollowMe`, `ai_vcmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player to follow.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatFollowMe(_ client: Int, from speaker: Int) throws(EngineError) {
        guard try aimTeamGoal(client, at: speaker) else { return }
        bots.states[client].team.teammate = speaker
        bots.states[client].team.teammateVisibleTime = bots.floatTime
        obeyOrder(client, from: speaker, .teamAccompany, until: bots.floatTime + BotTimes.teamAccompany)
        bots.states[client].team.formationDistance = 3.5 * 32
        bots.states[client].timers.arrive = 0
        try setTeamStatus(client)
        try rememberLastOrderedTask(client)
    }

    /// Has a bot go after its team's flag to return it (`BotVoiceChat_ReturnFlag`, `ai_vcmd.c`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The client number of the player who gave the order.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatReturnFlag(_ client: Int, from speaker: Int) throws(EngineError) {
        guard bots.gameType == GameType.captureTheFlag.rawValue else { return }
        obeyOrder(client, from: speaker, .returnFlag, until: bots.floatTime + BotTimes.returnFlag)
        bots.states[client].timers.rushBaseAway = 0
        try setTeamStatus(client)
    }

    /// Has a bot that leads its team say so (`BotVoiceChat_WhoIsLeader`, `ai_vcmd.c`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatWhoIsLeader(_ client: Int) throws(EngineError) {
        guard try isTeamPlayOn() else { return }
        let botName = try clientName(client, capacity: TeamMessage.capacity)
        guard botName.matchesIgnoringCase(bots.states[client].team.leader) else { return }
        try botInitialChat(client, type: "iamteamleader", variables: [])
        try sayChat(client, to: 0, .team)
        try voiceChatOnly(client, to: -1, VoiceChat.startLeader)
    }

    /// Has a bot remember that the speaker wants to defend or attack, and say so
    /// (`BotVoiceChat_WantOnDefense`, `BotVoiceChat_WantOnOffense`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - speaker: The speaker's client number.
    ///   - task: ``TeamTaskPreference/defender`` or ``TeamTaskPreference/attacker``.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func voiceChatWantTask(_ client: Int, from speaker: Int, _ task: TeamTaskPreference)
        throws(EngineError)
    {
        var preference = try teammateTaskPreference(client, teammate: speaker)
        preference.subtract([.defender, .attacker])
        preference.insert(task)
        try setTeammateTaskPreference(client, teammate: speaker, preference: preference)
        let name = try easyClientName(speaker, capacity: Self.nameCapacity)
        try botInitialChat(client, type: "keepinmind", variables: [name])
        try sayChat(client, to: speaker, .tell)
        try voiceChatOnly(client, to: speaker, VoiceChat.yes)
        try botAction(client, .affirmative)
    }
}
