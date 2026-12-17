// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_team.c (`BotValidTeamLeader`, `FindHumanTeamLeader`, `BotTeamAI`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Runs a bot's team play for one frame: finds or becomes its team's leader, and as leader gives orders
    /// (`BotTeamAI`, `ai_team.c`).
    ///
    /// A bot without a leader takes the first human team mate who hasn't declined, and otherwise, after a random
    /// wait, asks who leads and then announces itself. The leader gives team deathmatch orders five seconds after
    /// the team changes and then every two minutes, and capture the flag orders three seconds after the team or a
    /// flag changes; with no capture for four minutes, it may switch between the passive and the aggressive
    /// strategy.
    ///
    /// ```swift
    /// try runTeamAI(client)
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a library call fails.
    mutating func runTeamAI(_ client: Int) throws(EngineError) {
        guard bots.gameType >= GameType.team.rawValue else { return }
        let now = bots.floatTime
        if try !hasValidTeamLeader(client), try !findHumanTeamLeader(client) {
            try seekTeamLeader(client, now: now)
            return
        }
        bots.states[client].team.askLeaderTime = 0
        bots.states[client].team.becomeLeaderTime = 0
        let botName = try clientName(client, capacity: Self.nameCapacity)
        guard botName.matchesIgnoringCase(bots.states[client].team.leader) else { return }
        let count = try teammateCount(client)
        switch bots.gameType {
        case GameType.team.rawValue:
            if bots.states[client].team.teammateCount != count || bots.states[client].team.forceOrders {
                bots.states[client].team.giveOrdersTime = now
                bots.states[client].team.teammateCount = count
                bots.states[client].team.forceOrders = false
            }
            let giveOrdersTime = bots.states[client].team.giveOrdersTime
            if giveOrdersTime != 0, giveOrdersTime < now - 5 {
                try teamOrders(client)
                bots.states[client].team.giveOrdersTime = now + 120
            }
        case GameType.captureTheFlag.rawValue:
            let team = bots.states[client].team
            if team.teammateCount != count || team.hasFlagStatusChanged || team.forceOrders {
                bots.states[client].team.giveOrdersTime = now
                bots.states[client].team.teammateCount = count
                bots.states[client].team.hasFlagStatusChanged = false
                bots.states[client].team.forceOrders = false
            }
            if bots.states[client].team.lastFlagCaptureTime < now - 240 {
                bots.states[client].team.lastFlagCaptureTime = now
                if random.fraction() < 0.4 {
                    bots.states[client].team.ctfStrategy.formSymmetricDifference(.aggressive)
                    bots.states[client].team.giveOrdersTime = now
                }
            }
            let giveOrdersTime = bots.states[client].team.giveOrdersTime
            if giveOrdersTime != 0, giveOrdersTime < now - 3 {
                try captureTheFlagOrders(client)
                bots.states[client].team.giveOrdersTime = 0
            }
        default: break
        }
    }

    /// Has a bot with no team leader ask who leads, or announce itself, when its random wait is over.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - now: The AI's time, in seconds.
    /// - Throws: `EngineError` when a library call fails.
    private mutating func seekTeamLeader(_ client: Int, now: Float) throws(EngineError) {
        let team = bots.states[client].team
        if team.askLeaderTime == 0, team.becomeLeaderTime == 0 {
            if bots.states[client].enterGameTime + 10 > now {
                bots.states[client].team.askLeaderTime = now + 5 + random.fraction() * 10
            } else {
                bots.states[client].team.becomeLeaderTime = now + 5 + random.fraction() * 10
            }
        }
        let askLeaderTime = bots.states[client].team.askLeaderTime
        if askLeaderTime != 0, askLeaderTime < now {
            // Asked for a team leader and nobody answered.
            try botInitialChat(client, type: "whoisteamleader", variables: [])
            try sayChat(client, to: 0, .team)
            bots.states[client].team.askLeaderTime = 0
            bots.states[client].team.becomeLeaderTime = now + 8 + random.fraction() * 10
        }
        let becomeLeaderTime = bots.states[client].team.becomeLeaderTime
        if becomeLeaderTime != 0, becomeLeaderTime < now {
            try botInitialChat(client, type: "iamteamleader", variables: [])
            try sayChat(client, to: 0, .team)
            try sayVoiceTeamOrder(client, to: -1, VoiceChat.startLeader)
            setTeamLeaderUnterminated(client, try clientName(client, capacity: Self.nameCapacity))
            bots.states[client].team.becomeLeaderTime = 0
        }
    }

    /// Returns `true` if a bot has a team leader who is in the game (`BotValidTeamLeader`); otherwise, `false`.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether the leader's name is a client's.
    /// - Throws: `EngineError` when a name can't be read.
    func hasValidTeamLeader(_ client: Int) throws(EngineError) -> Bool {
        let leader = bots.states[client].team.leader
        guard !leader.isEmpty else { return false }
        return try clientNumber(named: leader) != -1
    }

    /// Takes the first human team mate who hasn't declined as a bot's team leader, and returns whether there was
    /// one (`FindHumanTeamLeader`, `ai_team.c`).
    ///
    /// A bot with no task to go back to then defends its base, as if the leader had told it to.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the bot has a human leader; otherwise, `false`.
    /// - Throws: `EngineError` when a library call fails.
    mutating func findHumanTeamLeader(_ client: Int) throws(EngineError) -> Bool {
        for player in 0..<Self.clientLimit {
            let entity = entities[player]
            guard entity.isInUse, !entity.shared.serverFlags.contains(.bot), !bots.notLeader[player] else { continue }
            guard try isSameTeam(client, entity: player) else { continue }
            bots.states[client].team.leader = try clientName(player, capacity: BotState.nameCapacity)
            if try !setLastOrderedTask(client) {
                // Go on defence by default.
                try voiceChatDefend(client, from: player, mode: ChatMode.tell.rawValue)
            }
            return true
        }
        return false
    }

    /// Copies a name into a bot's team leader as id's `strncpy` and the zero after the buffer do.
    ///
    /// id copies at most 32 bytes without a terminating zero and then writes the zero one byte past the 32-byte
    /// buffer, over the lowest byte of the next field, `askteamleader_time`, on the little-endian virtual machine.
    /// The port keeps both: a name of 32 bytes or more keeps its first 32, and the ask time loses its lowest
    /// mantissa byte.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - name: The leader's name.
    mutating func setTeamLeaderUnterminated(_ client: Int, _ name: String) {
        bots.states[client].team.leader = String(gameBytes: name.gameBytes.prefix(BotState.nameCapacity))
        let time = bots.states[client].team.askLeaderTime
        bots.states[client].team.askLeaderTime = Float(bitPattern: time.bitPattern & 0xFFFF_FF00)
    }
}
