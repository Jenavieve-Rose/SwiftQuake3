// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How many votes a client may call in a level (`MAX_VOTE_COUNT`, `g_local.h`).
    ///
    /// id never counts the votes called, so the limit never applies; the port keeps both.
    static let voteLimit: Int32 = 3

    /// The commands a vote may run (`Cmd_CallVote_f`, `g_cmds.c`).
    static let voteCommands: Set<String> = [
        "map_restart", "nextmap", "map", "g_gametype", "kick", "clientkick", "g_dowarmup", "timelimit", "fraglimit",
    ]

    /// The game types' names, by number, for a `g_gametype` vote (`gameNames`, `g_cmds.c`).
    static let gameTypeTitles = [
        "Free For All", "Tournament", "Single Player", "Team Deathmatch", "Capture the Flag", "One Flag CTF",
        "Overload", "Harvester",
    ]

    /// Runs `callvote`: starts a vote on a server command, the caller voting yes (`Cmd_CallVote_f`, `g_cmds.c`).
    ///
    /// A vote on `map` keeps the map rotation by setting `nextmap` back afterwards, and a passed vote still
    /// waiting to run is run first.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runCallVote(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let refusal: String? =
            variable(.allowVote).integer == 0
            ? "Voting not allowed here."
            : level.voteTime != 0
                ? "A vote is already in progress."
                : clients[client].persistent.voteCount >= Self.voteLimit
                    ? "You have called the maximum number of votes."
                    : clients[client].session.team == Team.spectator.rawValue
                        ? "Not allowed to call a vote as spectator." : nil
        if let refusal { return try services.sendServerCommand("print \"\(refusal)\n\"", to: number, in: &self) }
        let name = argument(1, capacity: Self.commandCapacity)
        let value = argument(2, capacity: Self.commandCapacity)
        let isValid = !name.contains(";") && !value.contains(";")
        guard isValid, Self.voteCommands.contains(name.lowercasedASCII) else {
            try services.sendServerCommand("print \"Invalid vote string.\n\"", to: number, in: &self)
            if isValid {
                let list =
                    "print \"Vote commands are: map_restart, nextmap, map <mapname>, g_gametype <n>, kick <player>, "
                    + "clientkick <clientnum>, g_doWarmup, timelimit <time>, fraglimit <frags>.\n\""
                try services.sendServerCommand(list, to: number, in: &self)
            }
            return
        }
        if level.voteExecuteTime != 0 {
            level.voteExecuteTime = 0
            services.executeConsoleText(QVMFormat.format("%s\n", .string(level.voteText)), timing: .append)
        }
        guard try setVoteText(name: name, value: value, for: number) else { return }
        let caller = QVMFormat.format("print \"%s called a vote.\n\"", .string(clients[client].persistent.netName))
        try services.sendServerCommand(caller, to: nil, in: &self)
        level.voteTime = level.time
        level.voteYes = 1
        level.voteNo = 0
        for other in 0..<level.maximumClients { clients[other].playerState.effects.remove(.voted) }
        clients[client].playerState.effects.insert(.voted)
        let strings = GameConfigurationStrings.self
        try services.setConfigurationString("\(level.voteTime)", at: strings.voteTime, in: &self)
        try services.setConfigurationString(level.voteDisplayText, at: strings.voteText, in: &self)
        try services.setConfigurationString("\(level.voteYes)", at: strings.voteYes, in: &self)
        try services.setConfigurationString("\(level.voteNo)", at: strings.voteNo, in: &self)
    }

    /// Sets the command a vote runs and the text players see, returning `false` after telling the caller why
    /// the vote can't be called; otherwise, `true` (the middle of `Cmd_CallVote_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - name: The vote's command.
    ///   - value: Its argument.
    ///   - number: The caller's entity.
    /// - Returns: Whether the vote may go ahead.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func setVoteText(name: String, value: String, for number: Int) throws(EngineError) -> Bool {
        let capacity = Self.commandCapacity
        let nextMap = String(gameBytes: services.variableText("nextmap").gameBytes.prefix(capacity - 1))
        switch name.lowercasedASCII {
        case "g_gametype":
            let type = QVMLibrary.integer(from: value)
            guard type != GameType.singlePlayer.rawValue, type >= 0, type < Int32(Self.gameTypeTitles.count) else {
                try services.sendServerCommand("print \"Invalid gametype.\n\"", to: number, in: &self)
                return false
            }
            level.voteText = formatted(capacity: capacity, "%s %d", .string(name), .integer(type))
            level.voteDisplayText = formatted(
                capacity: capacity, "%s %s", .string(name), .string(Self.gameTypeTitles[Int(type)]))
            return true
        case "map" where !nextMap.isEmpty:
            level.voteText = formatted(
                capacity: capacity, "%s %s; set nextmap \"%s\"", .string(name), .string(value), .string(nextMap))
        case "map":
            level.voteText = formatted(capacity: capacity, "%s %s", .string(name), .string(value))
        case "nextmap":
            guard !nextMap.isEmpty else {
                try services.sendServerCommand("print \"nextmap not set.\n\"", to: number, in: &self)
                return false
            }
            level.voteText = "vstr nextmap"
        default:
            level.voteText = formatted(capacity: capacity, "%s \"%s\"", .string(name), .string(value))
        }
        level.voteDisplayText = formatted(capacity: capacity, "%s", .string(level.voteText))
        return true
    }

    /// Runs `vote`: counts the client's yes or no, once a vote (`Cmd_Vote_f`, `g_cmds.c`).
    ///
    /// id counts yes for a first letter `y`, or a second letter `Y` or `1`; anything else is no. With no word
    /// the second letter is whatever the buffer held, which the port takes as 0.
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func runVote(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let refusal: String? =
            level.voteTime == 0
            ? "No vote in progress."
            : clients[client].playerState.effects.contains(.voted)
                ? "Vote already cast."
                : clients[client].session.team == Team.spectator.rawValue
                    ? "Not allowed to vote as spectator." : nil
        if let refusal { return try services.sendServerCommand("print \"\(refusal)\n\"", to: number, in: &self) }
        try services.sendServerCommand("print \"Vote cast.\n\"", to: number, in: &self)
        clients[client].playerState.effects.insert(.voted)
        let answer = Array(argument(1, capacity: 64).gameBytes) + [0, 0]
        let strings = GameConfigurationStrings.self
        if answer[0] == UInt8(ascii: "y") || answer[1] == UInt8(ascii: "Y") || answer[1] == UInt8(ascii: "1") {
            level.voteYes &+= 1
            try services.setConfigurationString("\(level.voteYes)", at: strings.voteYes, in: &self)
        } else {
            level.voteNo &+= 1
            try services.setConfigurationString("\(level.voteNo)", at: strings.voteNo, in: &self)
        }
    }
}
