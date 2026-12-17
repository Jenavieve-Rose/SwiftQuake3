// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_team.c (`BotCTFOrders_BothFlagsNotAtBase`, `BotCTFOrders_FlagNotAtBase`,
// `BotCTFOrders_EnemyFlagNotAtBase`, `BotCTFOrders_BothFlagsAtBase`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// One order of a fixed plan: which sorted team mate gets it, the chat, and the voice chat.
    typealias PlannedOrder = (index: Int, chat: String, voice: String)

    /// Returns the team mate at a place in a sorted list, or 0 past its end.
    ///
    /// id reads an array on the stack that the sort only partly fills when the team shrank since the last count;
    /// the port reads 0 where id would read what the stack held.
    ///
    /// - Parameters:
    ///   - mates: The sorted team mates.
    ///   - index: The place.
    /// - Returns: The team mate's client number.
    private static func mate(_ mates: [Int], _ index: Int) -> Int {
        mates.indices.contains(index) ? mates[index] : 0
    }

    /// Gives a fixed plan's orders, in order.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mates: The sorted team mates.
    ///   - plan: The orders.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func give(_ client: Int, _ mates: [Int], _ plan: [PlannedOrder]) throws(EngineError) {
        for planned in plan { try order(client, Self.mate(mates, planned.index), planned.chat, voice: planned.voice) }
    }

    /// Orders the nearest team mates to defend the base and the farthest to get the enemy flag.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mates: The sorted team mates.
    ///   - defenders: How many defend.
    ///   - attackers: How many attack.
    ///   - isFirstTold: Whether id sends every attacker's voice chat to the first team mate instead.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func defendAndAttack(
        _ client: Int, _ mates: [Int], defenders: Int, attackers: Int, isFirstTold: Bool = false
    ) throws(EngineError) {
        for index in 0..<max(0, defenders) {
            try order(client, Self.mate(mates, index), "cmd_defendbase", voice: VoiceChat.defend)
        }
        for index in 0..<max(0, attackers) {
            let mate = Self.mate(mates, mates.count - index - 1)
            let voiceTarget = isFirstTold ? Self.mate(mates, 0) : nil
            try order(client, mate, "cmd_getflag", voice: VoiceChat.getFlag, voiceTarget: voiceTarget)
        }
    }

    /// Orders a team mate to go with the flag carrier, or to get the enemy flag when no one carries it.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mate: The team mate's client number.
    ///   - carrier: The flag carrier's client number, or -1.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func orderToCarrier(_ client: Int, _ mate: Int, carrier: Int) throws(EngineError) {
        if carrier == -1 {
            try order(client, mate, "cmd_getflag", voice: VoiceChat.getFlag)
        } else if carrier == client {
            try order(client, mate, "cmd_accompanyme", voice: VoiceChat.followMe)
        } else {
            let carrierName = try clientName(carrier, capacity: Self.nameCapacity)
            try order(client, mate, "cmd_accompany", [carrierName], voice: VoiceChat.followFlagCarrier)
        }
    }

    /// Gives the orders for when both flags are taken (`BotCTFOrders_BothFlagsNotAtBase`).
    ///
    /// The team mates nearest the base go with the bot's flag carrier, and the farthest go after the enemy who took
    /// the bot's flag.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func ordersWithBothFlagsAway(_ client: Int) throws(EngineError) {
        let mates = try teammatesForOrders(client)
        let carrier = bots.states[client].team.flagCarrier
        let notCarrier = { (first: Int, other: Int) in Self.mate(mates, first) != carrier ? first : other }
        switch bots.states[client].team.teammateCount {
        case 1: break
        case 2: try give(client, mates, [(notCarrier(0, 1), "cmd_getflag", VoiceChat.getFlag)])
        case 3:
            try orderToCarrier(client, Self.mate(mates, notCarrier(0, 1)), carrier: carrier)
            try give(client, mates, [(notCarrier(2, 1), "cmd_getflag", VoiceChat.returnFlag)])
        default:
            let defenders = Self.teamShare(of: mates.count, 0.4, atMost: 4)
            let attackers = Self.teamShare(of: mates.count, 0.5, atMost: 5)
            for index in 0..<defenders where Self.mate(mates, index) != carrier {
                // With no carrier, id still skips a team mate numbered -1, which none is.
                try orderToCarrier(client, Self.mate(mates, index), carrier: carrier)
            }
            for index in 0..<attackers where Self.mate(mates, mates.count - index - 1) != carrier {
                try order(client, Self.mate(mates, mates.count - index - 1), "cmd_getflag", voice: VoiceChat.returnFlag)
            }
        }
    }

    /// Gives the orders for when the enemy has the bot's flag (`BotCTFOrders_FlagNotAtBase`).
    ///
    /// Some team mates stay at the base for the flag's return and the others go for the enemy flag; the aggressive
    /// strategy keeps fewer at the base.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func ordersWithOwnFlagAway(_ client: Int) throws(EngineError) {
        let mates = try teammatesForOrders(client)
        let isAggressive = bots.states[client].team.ctfStrategy.contains(.aggressive)
        switch bots.states[client].team.teammateCount {
        case 1: break
        case 2:
            try give(
                client, mates,
                [
                    (0, isAggressive ? "cmd_getflag" : "cmd_defendbase", VoiceChat.getFlag),
                    (1, "cmd_getflag", VoiceChat.getFlag),
                ])
        case 3:
            try give(
                client, mates,
                [
                    (0, "cmd_defendbase", isAggressive ? VoiceChat.getFlag : VoiceChat.defend),
                    (1, "cmd_getflag", VoiceChat.getFlag), (2, "cmd_getflag", VoiceChat.getFlag),
                ])
        default:
            if isAggressive {
                try defendAndAttack(
                    client, mates, defenders: Self.teamShare(of: mates.count, 0.2, atMost: 2),
                    attackers: Self.teamShare(of: mates.count, 0.7, atMost: 7))
            } else {
                try defendAndAttack(
                    client, mates, defenders: Self.teamShare(of: mates.count, 0.3, atMost: 3),
                    attackers: Self.teamShare(of: mates.count, 0.7, atMost: 6), isFirstTold: true)
            }
        }
    }

    /// Gives the orders for when the bot's team has the enemy flag (`BotCTFOrders_EnemyFlagNotAtBase`).
    ///
    /// Most team mates defend the base and the rest go with the carrier.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func ordersWithEnemyFlagAway(_ client: Int) throws(EngineError) {
        let mates = try teammatesForOrders(client)
        let carrier = bots.states[client].team.flagCarrier
        let notCarrier = { (first: Int, other: Int) in Self.mate(mates, first) != carrier ? first : other }
        switch mates.count {
        case 1: break
        case 2: try give(client, mates, [(notCarrier(0, 1), "cmd_defendbase", VoiceChat.defend)])
        case 3:
            try give(
                client, mates,
                [
                    (notCarrier(0, 1), "cmd_defendbase", VoiceChat.defend),
                    (notCarrier(2, 1), "cmd_defendbase", VoiceChat.defend),
                ])
        default:
            let defenders = Self.teamShare(of: mates.count, 0.6, atMost: 6)
            let attackers = Self.teamShare(of: mates.count, 0.3, atMost: 3)
            for index in 0..<defenders where Self.mate(mates, index) != carrier {
                try order(client, Self.mate(mates, index), "cmd_defendbase", voice: VoiceChat.defend)
            }
            for index in 0..<attackers where Self.mate(mates, mates.count - index - 1) != carrier {
                try orderToCarrier(client, Self.mate(mates, mates.count - index - 1), carrier: carrier)
            }
        }
    }

    /// Gives the orders for when both flags are at their bases (`BotCTFOrders_BothFlagsAtBase`).
    ///
    /// The team mates nearest the base defend it and the farthest go for the enemy flag; the aggressive strategy
    /// sends more.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func ordersWithBothFlagsAtBase(_ client: Int) throws(EngineError) {
        let mates = try teammatesForOrders(client)
        let isAggressive = bots.states[client].team.ctfStrategy.contains(.aggressive)
        switch mates.count {
        case 1: break
        case 2:
            try give(
                client, mates, [(0, "cmd_defendbase", VoiceChat.defend), (1, "cmd_getflag", VoiceChat.getFlag)])
        case 3:
            try give(
                client, mates,
                [
                    (0, "cmd_defendbase", VoiceChat.defend),
                    isAggressive ? (1, "cmd_getflag", VoiceChat.getFlag) : (1, "cmd_defendbase", VoiceChat.defend),
                    (2, "cmd_getflag", VoiceChat.getFlag),
                ])
        default:
            let defenders = Self.teamShare(of: mates.count, isAggressive ? 0.4 : 0.5, atMost: isAggressive ? 4 : 5)
            let attackers = Self.teamShare(of: mates.count, isAggressive ? 0.5 : 0.4, atMost: isAggressive ? 5 : 4)
            try defendAndAttack(client, mates, defenders: defenders, attackers: attackers)
        }
    }
}
