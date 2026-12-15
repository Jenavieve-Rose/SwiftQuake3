// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Starts warm-up when there are enough players, and restarts the level when it ends; in a tournament, brings
    /// in the next spectator in line (`CheckTournament`, `g_main.c`).
    ///
    /// A warm-up time of -1 means waiting for players; a later level time ends the warm-up with a `map_restart`.
    ///
    /// - Throws: `EngineError` when the server stops the module, or a variable can't be set.
    mutating func checkTournament() throws(EngineError) {
        guard level.playingClientCount != 0 else { return }
        let gameType = variable(.gameType).integer
        let isTournament = gameType == GameType.tournament.rawValue
        if isTournament {
            if level.playingClientCount < 2 { try addTournamentPlayer() }
        } else if gameType == GameType.singlePlayer.rawValue || level.warmUpTime == 0 {
            return
        }
        let isShortOfPlayers =
            !isTournament && gameType > GameType.team.rawValue
            ? playerCount(on: .red, ignoring: nil) < 1 || playerCount(on: .blue, ignoring: nil) < 1
            : level.playingClientCount != 2 && (isTournament || level.playingClientCount < 2)
        if isShortOfPlayers {
            if level.warmUpTime != -1 {
                level.warmUpTime = -1
                try setWarmUpString()
                try logPrint("Warmup:\n")
            }
            return
        }
        guard level.warmUpTime != 0 else { return }
        let warmUp = variable(.warmUp)
        if warmUp.modificationCount != level.warmUpModificationCount {
            level.warmUpModificationCount = warmUp.modificationCount
            level.warmUpTime = -1
        }
        if level.warmUpTime < 0 {
            // id's tournament checks for two players again here; a team game doesn't need to.
            level.warmUpTime = level.time &+ (warmUp.integer &- 1) &* 1000
            try setWarmUpString()
            return
        }
        if level.time > level.warmUpTime {
            level.warmUpTime &+= 10000
            try services.setVariable("g_restarted", to: "1")
            services.executeConsoleText("map_restart 0\n", timing: .append)
            level.isRestarted = true
        }
    }

    /// Writes the warm-up time to its configuration string.
    ///
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func setWarmUpString() throws(EngineError) {
        let text = QVMFormat.format("%i", .integer(level.warmUpTime))
        try services.setConfigurationString(text, at: GameConfigurationStrings.warmUp, in: &self)
    }

    /// Brings the spectator who has waited longest into a tournament with fewer than two players
    /// (`AddTournamentPlayer`, `g_main.c`).
    ///
    /// - Throws: `EngineError` when the server stops the module.
    mutating func addTournamentPlayer() throws(EngineError) {
        guard level.playingClientCount < 2, level.intermissionTime == 0 else { return }
        var next: Int?
        for number in 0..<level.maximumClients {
            let client = clients[number]
            guard client.persistent.connection == .connected, client.session.team == Team.spectator.rawValue,
                client.session.spectatorState != SpectatorState.scoreboard.rawValue,
                client.session.spectatorClient >= 0
            else { continue }
            if next.map({ client.session.spectatorTime < clients[$0].session.spectatorTime }) ?? true {
                next = number
            }
        }
        guard let next else { return }
        level.warmUpTime = -1
        try setTeam(of: next, to: "f")
    }

    /// Makes the tournament's winner or loser a spectator at the back of the line (`RemoveTournamentLoser` and
    /// `RemoveTournamentWinner`, `g_main.c`).
    ///
    /// - Parameter rank: 1 for the loser, 0 for the winner.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func removeTournamentPlayer(rank: Int) throws(EngineError) {
        guard level.playingClientCount == 2 else { return }
        let number = Int(level.sortedClients[rank])
        guard clients[number].persistent.connection == .connected else { return }
        try setTeam(of: number, to: "s")
    }

    /// Gives the tournament's winner a win and its loser a loss (`AdjustTournamentScores`, `g_main.c`).
    ///
    /// - Throws: `EngineError` when the server stops the module, or the log can't be written.
    mutating func adjustTournamentScores() throws(EngineError) {
        let winner = Int(level.sortedClients[0])
        if clients[winner].persistent.connection == .connected {
            clients[winner].session.wins &+= 1
            try takeUserInformation(of: winner)
        }
        let loser = Int(level.sortedClients[1])
        if clients[loser].persistent.connection == .connected {
            clients[loser].session.losses &+= 1
            try takeUserInformation(of: loser)
        }
    }
}
