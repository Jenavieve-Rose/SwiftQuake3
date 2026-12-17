// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How long after a limit is hit the intermission starts, in milliseconds (`INTERMISSION_DELAY_TIME`).
    static let intermissionDelay: Int32 = 1000

    /// Ends the level when a limit is hit, and moves on from the intermission (`CheckExitRules`, `g_main.c`).
    ///
    /// A limit hit queues the intermission, which starts a second later so that everyone sees the last frag.
    ///
    /// - Throws: `EngineError` when an engine call fails.
    mutating func checkExitRules() throws(EngineError) {
        if level.intermissionTime != 0 {
            try checkIntermissionExit()
            return
        }
        if level.intermissionQueued != 0 {
            if level.time &- level.intermissionQueued >= Self.intermissionDelay {
                level.intermissionQueued = 0
                try beginIntermission()
            }
            return
        }
        if isScoreTied() { return }
        let timeLimit = variable(.timeLimit).integer
        if timeLimit != 0 && level.warmUpTime == 0 && level.time &- level.startTime >= timeLimit &* 60000 {
            try services.sendServerCommand("print \"Timelimit hit.\n\"", to: nil, in: &self)
            try logExit("Timelimit hit.")
            return
        }
        guard level.playingClientCount >= 2 else { return }
        let gameType = variable(.gameType).integer
        let red = level.teamScores[Int(Team.red.rawValue)]
        let blue = level.teamScores[Int(Team.blue.rawValue)]
        if gameType < GameType.captureTheFlag.rawValue {
            let hasEnded = try hasHitFragLimit(red: red, blue: blue)
            if hasEnded { return }
        }
        let captureLimit = variable(.captureLimit).integer
        if gameType >= GameType.captureTheFlag.rawValue && captureLimit != 0 {
            for (score, team) in [(red, "Red"), (blue, "Blue")] where score >= captureLimit {
                try services.sendServerCommand("print \"\(team) hit the capturelimit.\n\"", to: nil, in: &self)
                try logExit("Capturelimit hit.")
                return
            }
        }
    }

    /// Ends the level if a team or a free player has reached `fraglimit`, announcing who (the frag limit in
    /// `CheckExitRules`, `g_main.c`).
    ///
    /// - Parameters:
    ///   - red: The red team's score.
    ///   - blue: The blue team's score.
    /// - Returns: `true` if the level ends; otherwise, `false`.
    /// - Throws: `EngineError` when the server stops the module or the log can't be written.
    private mutating func hasHitFragLimit(red: Int32, blue: Int32) throws(EngineError) -> Bool {
        let fragLimit = variable(.fragLimit).integer
        guard fragLimit != 0 else { return false }
        for (score, team) in [(red, "Red"), (blue, "Blue")] where score >= fragLimit {
            try services.sendServerCommand("print \"\(team) hit the fraglimit.\n\"", to: nil, in: &self)
            try logExit("Fraglimit hit.")
            return true
        }
        for number in 0..<Int(variable(.maximumClients).integer)
        where clients[number].persistent.connection == .connected
            && clients[number].session.team == Team.free.rawValue
            && clients[number].playerState[.score] >= fragLimit
        {
            try logExit("Fraglimit hit.")
            let text = QVMFormat.format(
                "print \"%s^7 hit the fraglimit.\n\"", .string(clients[number].persistent.netName))
            try services.sendServerCommand(text, to: nil, in: &self)
            return true
        }
        return false
    }

    /// Leaves the intermission once every person is ready, or ten seconds after the first is; never in the first
    /// five seconds, nor in a single-player game (`CheckIntermissionExit`, `g_main.c`).
    ///
    /// The first 16 clients' readiness goes to every player's `STAT_CLIENTS_READY`. Bots don't count.
    ///
    /// - Throws: `EngineError` when the server stops the module.
    mutating func checkIntermissionExit() throws(EngineError) {
        guard variable(.gameType).integer != GameType.singlePlayer.rawValue else { return }
        let limit = Int(variable(.maximumClients).integer)
        var ready = 0
        var notReady = 0
        var readyMask: Int32 = 0
        for number in 0..<limit where clients[number].persistent.connection == .connected {
            let entity = Int(clients[number].playerState.clientNumber)
            if entities[entity].shared.serverFlags.contains(.bot) { continue }
            if clients[number].isReadyToExit {
                ready += 1
                if number < 16 { readyMask |= 1 << number }
            } else {
                notReady += 1
            }
        }
        for number in 0..<limit where clients[number].persistent.connection == .connected {
            clients[number].playerState[.clientsReady] = readyMask
        }
        if level.time < level.intermissionTime &+ 5000 { return }
        guard ready != 0 else {
            level.isReadyToExit = false
            return
        }
        guard notReady != 0 else { return try exitLevel() }
        if !level.isReadyToExit {
            level.isReadyToExit = true
            level.exitTime = level.time
        }
        if level.time < level.exitTime &+ 10000 { return }
        try exitLevel()
    }

    /// Ends the level after the intermission: a tournament restarts without its loser, and any other game goes to
    /// `nextmap` with every player connecting again (`ExitLevel`, `g_main.c`).
    ///
    /// - Throws: `EngineError` when the server stops the module, or a variable can't be set.
    mutating func exitLevel() throws(EngineError) {
        try endInterbreedingMatch()
        if variable(.gameType).integer == GameType.tournament.rawValue {
            if !level.isRestarted {
                try removeTournamentPlayer(rank: 1)
                services.executeConsoleText("map_restart 0\n", timing: .append)
                level.isRestarted = true
                level.changeMap = nil
                level.intermissionTime = 0
            }
            return
        }
        services.executeConsoleText("vstr nextmap\n", timing: .append)
        level.changeMap = nil
        level.intermissionTime = 0
        level.teamScores[Int(Team.red.rawValue)] = 0
        level.teamScores[Int(Team.blue.rawValue)] = 0
        let limit = Int(variable(.maximumClients).integer)
        for number in 0..<limit where clients[number].persistent.connection == .connected {
            clients[number].playerState[.score] = 0
        }
        try writeSessionData()
        for number in 0..<limit where clients[number].persistent.connection == .connected {
            clients[number].persistent.connection = .connecting
        }
    }

    /// Returns `true` if the two best players, or the teams, have the same score; otherwise, `false`
    /// (`ScoreIsTied`, `g_main.c`).
    ///
    /// - Returns: Whether the score is tied; never with fewer than two players.
    func isScoreTied() -> Bool {
        guard level.playingClientCount >= 2 else { return false }
        if variable(.gameType).integer >= GameType.team.rawValue {
            return level.teamScores[Int(Team.red.rawValue)] == level.teamScores[Int(Team.blue.rawValue)]
        }
        let score = PersistentStatistic.score.rawValue
        let first = clients[Int(level.sortedClients[0])].playerState.persistent[score]
        let second = clients[Int(level.sortedClients[1])].playerState.persistent[score]
        return first == second
    }

    /// Queues the intermission and writes the scores to the log (`LogExit`, `g_main.c`).
    ///
    /// - Parameter reason: Why the level ends, for the log.
    /// - Throws: `EngineError` when an engine call fails.
    mutating func logExit(_ reason: String) throws(EngineError) {
        try logPrint("Exit: %s\n", .string(reason))
        level.intermissionQueued = level.time
        try services.setConfigurationString("1", at: GameConfigurationStrings.intermission, in: &self)
        if variable(.gameType).integer >= GameType.team.rawValue {
            try logPrint(
                "red:%i  blue:%i\n", .integer(level.teamScores[Int(Team.red.rawValue)]),
                .integer(level.teamScores[Int(Team.blue.rawValue)]))
        }
        for rank in 0..<min(level.connectedClientCount, 32) {
            let number = Int(level.sortedClients[rank])
            let client = clients[number]
            guard client.session.team != Team.spectator.rawValue, client.persistent.connection != .connecting else {
                continue
            }
            let ping = min(client.playerState.ping, 999)
            try logPrint(
                "score: %i  ping: %i  client: %i %s\n",
                .integer(client.playerState.persistent[PersistentStatistic.score.rawValue]), .integer(ping),
                .integer(Int32(number)), .string(client.persistent.netName))
        }
    }
}
