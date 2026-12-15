// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The longest scoreboard a `scores` command carries, in bytes after its counts (`DeathmatchScoreboardMessage`).
    static let scoreboardCapacity = 1024

    /// Sends a client the scoreboard: for each connected client, in rank order, its score, ping, minutes played and
    /// awards (`DeathmatchScoreboardMessage`, `g_cmds.c`).
    ///
    /// The list stops before the entry that would take it past 1024 bytes; the count sent is of those it holds.
    ///
    /// ```swift
    /// try game.sendScoreboard(to: 0)   // "scores 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0"
    /// ```
    ///
    /// - Parameter number: The client's number.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func sendScoreboard(to number: Int) throws(EngineError) {
        var text = ""
        var count = 0
        while count < level.connectedClientCount {
            let sorted = Int(level.sortedClients[count])
            let client = clients[sorted]
            let ping = client.persistent.connection == .connecting ? -1 : min(client.playerState.ping, 999)
            let accuracy =
                client.accuracyShots != 0 ? client.accuracyHits &* 100 / client.accuracyShots : 0
            let isPerfect = client.playerState[.rank] == 0 && client.playerState[.killed] == 0
            let fields: [Int32] = [
                Int32(sorted), client.playerState[.score], ping, (level.time &- client.persistent.enterTime) / 60000,
                0, entities[sorted].state.powerups, accuracy, client.playerState[.impressiveCount],
                client.playerState[.excellentCount], client.playerState[.gauntletFragCount],
                client.playerState[.defendCount], client.playerState[.assistCount], isPerfect ? 1 : 0,
                client.playerState[.captures],
            ]
            let entry = fields.map { " \($0)" }.joined()
            guard text.utf8.count + entry.utf8.count <= Self.scoreboardCapacity else { break }
            text += entry
            count += 1
        }
        let red = level.teamScores[Int(Team.red.rawValue)]
        let blue = level.teamScores[Int(Team.blue.rawValue)]
        try services.sendServerCommand("scores \(count) \(red) \(blue)\(text)", to: number, in: &self)
    }

    /// Makes a spectator who follows a player a free spectator again (`StopFollowing`, `g_cmds.c`).
    ///
    /// - Parameter number: The spectator's entity.
    mutating func stopFollowing(_ number: Int) {
        guard let client = entities[number].client else { return }
        clients[client].playerState[.team] = Team.spectator.rawValue
        clients[client].session.team = Team.spectator.rawValue
        clients[client].session.spectatorState = SpectatorState.free.rawValue
        clients[client].playerState.movementFlags &= ~MovementFlags.follow.rawValue
        entities[number].shared.serverFlags.remove(.bot)
        clients[client].playerState.clientNumber = Int32(number)
    }

    /// Moves a client to the team `name` asks for, if the rules allow it, and starts it again there (`SetTeam`,
    /// `g_cmds.c`).
    ///
    /// The names are `scoreboard` or `score`, `follow1`, `follow2`, `spectator` or `s`, and in a team game `red`
    /// or `r` and `blue` or `b`, any other name picking the smaller team; in other games any other name joins the
    /// game. A full tournament, or a full game under `g_maxGameClients`, makes the client a spectator instead.
    ///
    /// ```swift
    /// try game.setTeam(of: 0, to: "spectator")
    /// ```
    ///
    /// - Parameters:
    ///   - number: The client's number.
    ///   - name: The team's name, without case.
    /// - Throws: `EngineError` when the server stops the module or a leaving player's death fails.
    mutating func setTeam(of number: Int, to name: String) throws(EngineError) {
        let lowered = name.lowercasedASCII
        var team = Team.free
        var state = SpectatorState.none
        var followed: Int32 = 0
        switch lowered {
        case "scoreboard", "score": (team, state) = (.spectator, .scoreboard)
        case "follow1": (team, state, followed) = (.spectator, .following, -1)
        case "follow2": (team, state, followed) = (.spectator, .following, -2)
        case "spectator", "s": (team, state) = (.spectator, .free)
        default:
            if variable(.gameType).integer >= GameType.team.rawValue {
                team =
                    ["red", "r"].contains(lowered)
                    ? .red : ["blue", "b"].contains(lowered) ? .blue : pickTeam(ignoring: number)
                if try isTooBig(team, for: number) { return }
            }
        }
        let gameClientLimit = variable(.maximumGameClients).integer
        if variable(.gameType).integer == GameType.tournament.rawValue && level.nonSpectatorClientCount >= 2 {
            team = .spectator
        } else if gameClientLimit > 0 && level.nonSpectatorClientCount >= gameClientLimit {
            team = .spectator
        }
        let oldTeam = clients[number].session.team
        if team.rawValue == oldTeam && team != .spectator { return }
        if clients[number].playerState[.health] <= 0 { try copyToBodyQueue(number) }
        clients[number].persistent.teamState.phase = .beginning
        if oldTeam != Team.spectator.rawValue { try killForChange(number, health: 0) }
        if team == .spectator { clients[number].session.spectatorTime = level.time }
        clients[number].session.team = team.rawValue
        clients[number].session.spectatorState = state.rawValue
        clients[number].session.spectatorClient = followed
        clients[number].session.teamLeader = 0
        try updateLeaders(after: number, joined: team, leaving: oldTeam)
        try broadcastTeamChange(of: number, from: oldTeam)
        try takeUserInformation(of: number)
        try beginClient(number)
    }

    /// Gives a team a leader when a client joins it, and the team the client left a new one if it needs one (the
    /// leaders in `SetTeam`, `g_cmds.c`).
    ///
    /// A client joining a team without a leader leads it, and so does a person joining a team that a bot leads.
    ///
    /// - Parameters:
    ///   - number: The client's number.
    ///   - team: The team it joined.
    ///   - oldTeam: The team it left.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func updateLeaders(after number: Int, joined team: Team, leaving oldTeam: Int32)
        throws(EngineError)
    {
        if team == .red || team == .blue {
            let leader = teamLeader(of: team.rawValue)
            let isBot = entities[number].shared.serverFlags.contains(.bot)
            if leader == nil || leader.map({ !isBot && entities[$0].shared.serverFlags.contains(.bot) }) == true {
                try setLeader(of: team.rawValue, to: number)
            }
        }
        if oldTeam == Team.red.rawValue || oldTeam == Team.blue.rawValue { checkTeamLeader(of: oldTeam) }
    }

    /// Returns `true` if `team` already has more than one player more than the other team, and tells the client so,
    /// under `g_teamForceBalance`; otherwise, `false` (part of `SetTeam`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - team: The team the client asks for.
    ///   - number: The client's number, not counted.
    /// - Returns: Whether the request is refused.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func isTooBig(_ team: Team, for number: Int) throws(EngineError) -> Bool {
        guard variable(.teamForceBalance).integer != 0 else { return false }
        let blue = playerCount(on: .blue, ignoring: number)
        let red = playerCount(on: .red, ignoring: number)
        let target = Int(clients[number].playerState.clientNumber)
        if team == .red && red - blue > 1 {
            try services.sendServerCommand("cp \"Red team has too many players.\n\"", to: target, in: &self)
            return true
        }
        if team == .blue && blue - red > 1 {
            try services.sendServerCommand("cp \"Blue team has too many players.\n\"", to: target, in: &self)
            return true
        }
        return false
    }

    /// Tells everyone which team a client joined (`BroadcastTeamChange`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - number: The client's number.
    ///   - oldTeam: The team it left; a spectator who stays one is not announced.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func broadcastTeamChange(of number: Int, from oldTeam: Int32) throws(EngineError) {
        let joined: String
        switch clients[number].session.team {
        case Team.red.rawValue: joined = "the red team"
        case Team.blue.rawValue: joined = "the blue team"
        case Team.spectator.rawValue where oldTeam != Team.spectator.rawValue: joined = "the spectators"
        case Team.free.rawValue: joined = "the battle"
        default: return
        }
        let text = QVMFormat.format(
            "cp \"%s^7 joined %s.\n\"", .string(clients[number].persistent.netName), .string(joined))
        try services.sendServerCommand(text, to: nil, in: &self)
    }
}
