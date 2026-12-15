// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The longest player name a leader vote compares, its terminating zero included (`MAX_NETNAME`).
    static let leaderNameCapacity = 36

    /// Runs `callteamvote`: starts a vote among a team's players to make one of them leader, the caller voting
    /// yes (`Cmd_CallTeamVote_f`, `g_cmds.c`).
    ///
    /// `leader` alone names the caller; a number of up to three digits names a client slot; anything else is
    /// a team-mate's name, compared without colours or case.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runCallTeamVote(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let team = clients[client].session.team
        guard team == Team.red.rawValue || team == Team.blue.rawValue else { return }
        let side = team == Team.red.rawValue ? 0 : 1
        let refusal: String? =
            variable(.allowVote).integer == 0
            ? "Voting not allowed here."
            : level.teamVoteTime[side] != 0
                ? "A team vote is already in progress."
                : clients[client].persistent.teamVoteCount >= Self.voteLimit
                    ? "You have called the maximum number of team votes." : nil
        if let refusal { return try services.sendServerCommand("print \"\(refusal)\n\"", to: number, in: &self) }
        let name = argument(1, capacity: Self.commandCapacity)
        var value = ""
        if services.argumentCount > 2 {
            for index in 2..<services.argumentCount {
                if index > 2 { value += " " }
                let room = Self.commandCapacity - value.gameBytes.count
                value += argument(index, capacity: max(room, 1))
            }
        }
        if name.contains(";") || value.contains(";") {
            return try services.sendServerCommand("print \"Invalid vote string.\n\"", to: number, in: &self)
        }
        guard name.lowercasedASCII == "leader" else {
            try services.sendServerCommand("print \"Invalid vote string.\n\"", to: number, in: &self)
            let list = "print \"Team vote commands are: leader <player>.\n\""
            return try services.sendServerCommand(list, to: number, in: &self)
        }
        guard let leader = try voteLeader(value, team: team, for: number) else { return }
        try startTeamVote(QVMFormat.format("%s %i", .string(name), .integer(Int32(leader))), side: side, by: number)
    }

    /// Returns the client a leader vote names, telling the caller when it names no one
    /// (the `leader` case of `Cmd_CallTeamVote_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - value: The words after `leader`.
    ///   - team: The caller's team.
    ///   - number: The caller's entity.
    /// - Returns: The client, or `nil` when the vote can't be called.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func voteLeader(_ value: String, team: Int32, for number: Int) throws(EngineError) -> Int? {
        guard let client = entities[number].client else { return nil }
        let bytes = value.gameBytes
        guard !bytes.isEmpty else { return Int(clients[client].playerState.clientNumber) }
        let digits = bytes.prefix(3).prefix { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }.count
        if digits == 3 || digits == bytes.count {
            let slot = QVMLibrary.integer(from: value)
            if slot < 0 || slot >= level.maximumClients {
                let text = QVMFormat.format("print \"Bad client slot: %i\n\"", .integer(slot))
                try services.sendServerCommand(text, to: number, in: &self)
                return nil
            }
            if !entities[Int(slot)].isInUse {
                let text = QVMFormat.format("print \"Client %i is not active\n\"", .integer(slot))
                try services.sendServerCommand(text, to: number, in: &self)
                return nil
            }
            return Int(slot)
        }
        let wanted = Self.truncated(value, to: Self.leaderNameCapacity).withoutColourCodes.lowercasedASCII
        let found = (0..<max(level.maximumClients, 0)).first {
            clients[$0].persistent.connection != .disconnected && clients[$0].session.team == team
                && Self.truncated(clients[$0].persistent.netName, to: Self.leaderNameCapacity).withoutColourCodes
                    .lowercasedASCII == wanted
        }
        guard let found else {
            let text = QVMFormat.format("print \"%s is not a valid player on your team.\n\"", .string(value))
            try services.sendServerCommand(text, to: number, in: &self)
            return nil
        }
        return found
    }

    /// Returns text cut to fit a buffer of `capacity` bytes with its terminating zero (`Q_strncpyz`).
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - capacity: The buffer's size in bytes.
    /// - Returns: At most `capacity - 1` bytes of `text`.
    static func truncated(_ text: String, to capacity: Int) -> String {
        String(gameBytes: Array(text.gameBytes.prefix(capacity - 1)))
    }

    /// Starts a team vote: tells the team, counts the caller's yes, and sends the vote's configuration strings
    /// (the end of `Cmd_CallTeamVote_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - text: The vote's command, `leader` and a client number.
    ///   - side: 0 for the red team, 1 for the blue.
    ///   - number: The caller's entity.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func startTeamVote(_ text: String, side: Int, by number: Int) throws(EngineError) {
        guard let caller = entities[number].client else { return }
        let team = clients[caller].session.team
        level.teamVoteText[side] = Self.truncated(text, to: Self.commandCapacity)
        let called = QVMFormat.format(
            "print \"%s called a team vote.\n\"", .string(clients[caller].persistent.netName))
        for client in 0..<max(level.maximumClients, 0)
        where clients[client].persistent.connection != .disconnected && clients[client].session.team == team {
            try services.sendServerCommand(called, to: client, in: &self)
        }
        level.teamVoteTime[side] = level.time
        level.teamVoteYes[side] = 1
        level.teamVoteNo[side] = 0
        for client in 0..<max(level.maximumClients, 0) where clients[client].session.team == team {
            clients[client].playerState.effects.remove(.teamVoted)
        }
        clients[caller].playerState.effects.insert(.teamVoted)
        let strings = GameConfigurationStrings.self
        try services.setConfigurationString("\(level.teamVoteTime[side])", at: strings.teamVoteTime + side, in: &self)
        try services.setConfigurationString(level.teamVoteText[side], at: strings.teamVoteText + side, in: &self)
        try services.setConfigurationString("\(level.teamVoteYes[side])", at: strings.teamVoteYes + side, in: &self)
        try services.setConfigurationString("\(level.teamVoteNo[side])", at: strings.teamVoteNo + side, in: &self)
    }

    /// Runs `teamvote`: counts a team player's yes or no in its team's vote (`Cmd_TeamVote_f`, `g_cmds.c`).
    ///
    /// The answer is yes when it starts with `y`, or its second letter is `Y` or `1`, as id tests it.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runTeamVote(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let team = clients[client].session.team
        guard team == Team.red.rawValue || team == Team.blue.rawValue else { return }
        let side = team == Team.red.rawValue ? 0 : 1
        let refusal: String? =
            level.teamVoteTime[side] == 0
            ? "No team vote in progress."
            : clients[client].playerState.effects.contains(.teamVoted) ? "Team vote already cast." : nil
        if let refusal { return try services.sendServerCommand("print \"\(refusal)\n\"", to: number, in: &self) }
        try services.sendServerCommand("print \"Team vote cast.\n\"", to: number, in: &self)
        clients[client].playerState.effects.insert(.teamVoted)
        let answer = Array(argument(1, capacity: 64).gameBytes) + [0, 0]
        let strings = GameConfigurationStrings.self
        if answer[0] == UInt8(ascii: "y") || answer[1] == UInt8(ascii: "Y") || answer[1] == UInt8(ascii: "1") {
            level.teamVoteYes[side] &+= 1
            try services.setConfigurationString("\(level.teamVoteYes[side])", at: strings.teamVoteYes + side, in: &self)
        } else {
            level.teamVoteNo[side] &+= 1
            try services.setConfigurationString("\(level.teamVoteNo[side])", at: strings.teamVoteNo + side, in: &self)
        }
    }
}
