// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_team.c (`BotSayTeamOrderAlways`, `BotSayTeamOrder`, `BotVoiceChat`, `BotVoiceChatOnly`,
// `BotSayVoiceTeamOrder`, `BotCreateGroup`, `BotTeamOrders`, `BotCTFOrders`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Has a bot tell the chat it has ready to a team mate, or put it in its own console queue when the team mate
    /// is itself (`BotSayTeamOrderAlways`, `ai_team.c`).
    ///
    /// A leader that orders itself reads its own order as a team chat, `(name): order`, so that `BotMatchMessage`
    /// acts on it in a later frame.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The team mate's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func sayTeamOrderAlways(_ client: Int, to target: Int) throws(EngineError) {
        let chatState = bots.states[client].chatState
        guard client == target else {
            try sayChat(client, to: target, .tell)
            return
        }
        let message = try botChatMessage(chatState, capacity: TeamMessage.capacity)
        let name = try clientName(client, capacity: Self.nameCapacity)
        let escape = Self.chatEscape
        let line = formatted(
            capacity: TeamMessage.capacity, "%s(%s%s)%s: %s", .string(escape), .string(name), .string(escape),
            .string(escape), .string(message))
        try queueBotConsoleMessage(chatState, kind: .chat, line)
    }

    /// Has a bot give the order it has ready to a team mate (`BotSayTeamOrder`, `ai_team.c`).
    ///
    /// Quake III Arena says the order; Team Arena's voice orders replace it at Phase 17.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The team mate's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func sayTeamOrder(_ client: Int, to target: Int) throws(EngineError) {
        try sayTeamOrderAlways(client, to: target)
    }

    /// Has a bot send a voice chat to one player, or to its team (`BotVoiceChat`, `ai_team.c`).
    ///
    /// Quake III Arena's game has no voice chats, so this does nothing; Team Arena's `vsay_team` and `vtell` come
    /// at Phase 17.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The player's client number, or -1 for the team.
    ///   - voiceChat: The voice chat's name, one of ``VoiceChat``.
    /// - Throws: Never in Quake III Arena; the signature is Team Arena's.
    mutating func voiceChat(_ client: Int, to target: Int, _ voiceChat: String) throws(EngineError) {}

    /// Has a bot send a voice chat without its text to one player, or to its team (`BotVoiceChatOnly`, `ai_team.c`).
    ///
    /// Quake III Arena's game has no voice chats, so this does nothing; Team Arena's `vosay_team` and `votell` come
    /// at Phase 17.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The player's client number, or -1 for the team.
    ///   - voiceChat: The voice chat's name, one of ``VoiceChat``.
    /// - Throws: Never in Quake III Arena; the signature is Team Arena's.
    mutating func voiceChatOnly(_ client: Int, to target: Int, _ voiceChat: String) throws(EngineError) {}

    /// Has a bot send the voice chat of an order (`BotSayVoiceTeamOrder`, `ai_team.c`), which Quake III Arena leaves
    /// out.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - target: The team mate's client number, or -1 for the team.
    ///   - voiceChat: The voice chat's name, one of ``VoiceChat``.
    /// - Throws: Never in Quake III Arena; the signature is Team Arena's.
    mutating func sayVoiceTeamOrder(_ client: Int, to target: Int, _ voiceChat: String) throws(EngineError) {}

    /// Has a bot order a team mate, by name, with one of the bot's chats and a voice chat.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mate: The team mate's client number.
    ///   - chat: The chat's type, such as `cmd_getflag`.
    ///   - more: The chat's variables after the team mate's name.
    ///   - voice: The voice chat, one of ``VoiceChat``.
    ///   - voiceTarget: Whom the voice chat goes to, when id sends it to someone other than `mate`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func order(
        _ client: Int, _ mate: Int, _ chat: String, _ more: [String] = [], voice: String, voiceTarget: Int? = nil
    ) throws(EngineError) {
        let name = try clientName(mate, capacity: Self.nameCapacity)
        try botInitialChat(client, type: chat, variables: [name] + more)
        try sayTeamOrder(client, to: mate)
        try sayVoiceTeamOrder(client, to: voiceTarget ?? mate, voice)
    }

    /// Has a bot tell each team mate of a group after the first to go with the first (`BotCreateGroup`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - group: The group's client numbers, its leader first.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func createGroup(_ client: Int, _ group: ArraySlice<Int>) throws(EngineError) {
        guard let leader = group.first else { return }
        let leaderName = try clientName(leader, capacity: Self.nameCapacity)
        for mate in group.dropFirst() {
            let name = try clientName(mate, capacity: Self.nameCapacity)
            if leader == client {
                try botInitialChat(client, type: "cmd_accompanyme", variables: [name])
            } else {
                try botInitialChat(client, type: "cmd_accompany", variables: [name, leaderName])
            }
            try sayTeamOrderAlways(client, to: mate)
        }
    }

    /// Has a team deathmatch leader pair its team mates off, each following the other (`BotTeamOrders`).
    ///
    /// Three team mates make one pair and a free player, four two pairs, five a pair and a three, and six to ten
    /// pairs; more get no orders.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func teamOrders(_ client: Int) throws(EngineError) {
        let mates = try teammatesInGame(client)
        switch mates.count {
        case 1, 2: break
        case 3: try createGroup(client, mates[0..<2])
        case 4:
            try createGroup(client, mates[0..<2])
            try createGroup(client, mates[2..<4])
        case 5:
            try createGroup(client, mates[0..<2])
            try createGroup(client, mates[2..<5])
        default:
            guard mates.count <= 10 else { break }
            for pair in 0..<(mates.count / 2) { try createGroup(client, mates[(pair * 2)..<(pair * 2 + 2)]) }
        }
    }

    /// Has a capture the flag leader give the orders that fit where both flags are (`BotCTFOrders`, `ai_team.c`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func captureTheFlagOrders(_ client: Int) throws(EngineError) {
        let team = bots.states[client].team
        let isRed = try botTeam(client) == .red
        let own = isRed ? team.redFlagStatus : team.blueFlagStatus
        let enemy = isRed ? team.blueFlagStatus : team.redFlagStatus
        switch own &* 2 &+ enemy {
        case 0: try ordersWithBothFlagsAtBase(client)
        case 1: try ordersWithEnemyFlagAway(client)
        case 2: try ordersWithOwnFlagAway(client)
        case 3: try ordersWithBothFlagsAway(client)
        default: break
        }
    }

    /// Returns a bot's team mates sorted for capture the flag orders: by travel time to the bot's flag, then by
    /// task preference.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The client numbers.
    /// - Throws: `EngineError` when a library call fails.
    mutating func teammatesForOrders(_ client: Int) throws(EngineError) -> [Int] {
        try teammatesByTaskPreference(client, try teammatesByBaseTravelTime(client))
    }

    /// Returns a share of a number of team mates, rounded as id rounds it, at most a limit.
    ///
    /// id writes `(int) (float) n * share + 0.5`, which the bytecode works out in single precision.
    ///
    /// - Parameters:
    ///   - count: The number of team mates.
    ///   - share: The share, such as 0.4.
    ///   - limit: The most the result may be.
    /// - Returns: The number of team mates.
    static func teamShare(of count: Int, _ share: Float, atMost limit: Int) -> Int {
        min(Int(Float(count) * share + 0.5), limit)
    }
}
