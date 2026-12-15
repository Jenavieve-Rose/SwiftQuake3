// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The score configuration strings show for a player who isn't there (`SCORE_NOT_PRESENT`, `bg_public.h`).
    static let scoreNotPresent: Int32 = -9999

    /// The bit of a rank that marks a tie (`RANK_TIED_FLAG`, `bg_public.h`).
    static let rankTiedFlag: Int32 = 0x4000

    /// Compares two clients for the scoreboard: players by score, best first, then spectators in the order they
    /// came (`SortRanks`, `g_main.c`).
    ///
    /// A spectator on the scoreboard, or following a player that isn't there, goes after anyone whichever side it
    /// is on, so this isn't an order: ``QVMLibrary/sort(_:count:by:)`` gives the bytecode's result with it.
    ///
    /// - Parameters:
    ///   - first: One client's number.
    ///   - second: The other's.
    /// - Returns: -1 when `first` goes first, 1 when `second` does, and 0 otherwise.
    func compareRanks(_ first: Int32, _ second: Int32) -> Int {
        let one = clients[Int(first)]
        let other = clients[Int(second)]
        let scoreboard = SpectatorState.scoreboard.rawValue
        if one.session.spectatorState == scoreboard || one.session.spectatorClient < 0 { return 1 }
        if other.session.spectatorState == scoreboard || other.session.spectatorClient < 0 { return -1 }
        if one.persistent.connection == .connecting { return 1 }
        if other.persistent.connection == .connecting { return -1 }
        let spectator = Team.spectator.rawValue
        if one.session.team == spectator && other.session.team == spectator {
            return one.session.spectatorTime < other.session.spectatorTime
                ? -1 : one.session.spectatorTime > other.session.spectatorTime ? 1 : 0
        }
        if one.session.team == spectator { return 1 }
        if other.session.team == spectator { return -1 }
        let score = (one.playerState[.score], other.playerState[.score])
        return score.0 > score.1 ? -1 : score.0 < score.1 ? 1 : 0
    }

    /// Counts the clients, sorts them by rank, sets each player's rank and the two score configuration
    /// strings, then checks the exit rules (`CalculateRanks`, `g_main.c`).
    ///
    /// The first two playing clients become the ones spectators follow by default.
    ///
    /// - Throws: `EngineError` when the server stops the module or the log can't be written.
    mutating func calculateRanks() throws(EngineError) {
        countClients()
        var sorted = level.sortedClients
        QVMLibrary.sort(&sorted, count: level.connectedClientCount) { compareRanks($0, $1) }
        level.sortedClients = sorted
        let gameType = variable(.gameType).integer
        let red = level.teamScores[Int(Team.red.rawValue)]
        let blue = level.teamScores[Int(Team.blue.rawValue)]
        if gameType >= GameType.team.rawValue {
            for index in 0..<level.connectedClientCount {
                clients[Int(level.sortedClients[index])].playerState[.rank] = red == blue ? 2 : red > blue ? 0 : 1
            }
        } else {
            rankPlayers(isSinglePlayer: gameType == GameType.singlePlayer.rawValue)
        }
        let scores: (Int32, Int32)
        if gameType >= GameType.team.rawValue {
            scores = (red, blue)
        } else {
            scores = (rankedScore(0), rankedScore(1))
        }
        let strings = GameConfigurationStrings.self
        try services.setConfigurationString(
            QVMFormat.format("%i", .integer(scores.0)), at: strings.firstScore, in: &self)
        try services.setConfigurationString(
            QVMFormat.format("%i", .integer(scores.1)), at: strings.secondScore, in: &self)
        try checkExitRules()
        if level.intermissionTime != 0 { try sendScoreboardToAll() }
    }

    /// Counts the connected, playing and voting clients, lists the connected ones in ``GameLevel/sortedClients``
    /// in slot order, and picks the first two players for spectators to follow (the counting in
    /// `CalculateRanks`, `g_main.c`).
    ///
    /// Bots don't vote, and a client still connecting neither plays nor votes.
    private mutating func countClients() {
        level.firstFollowed = -1
        level.secondFollowed = -1
        level.connectedClientCount = 0
        level.nonSpectatorClientCount = 0
        level.playingClientCount = 0
        level.votingClientCount = 0
        level.teamVotingClientCount = [0, 0]
        for number in 0..<level.maximumClients where clients[number].persistent.connection != .disconnected {
            level.sortedClients[level.connectedClientCount] = Int32(number)
            level.connectedClientCount += 1
            let team = clients[number].session.team
            guard team != Team.spectator.rawValue else { continue }
            level.nonSpectatorClientCount += 1
            guard clients[number].persistent.connection == .connected else { continue }
            level.playingClientCount += 1
            if !entities[number].shared.serverFlags.contains(.bot) {
                level.votingClientCount += 1
                if team == Team.red.rawValue { level.teamVotingClientCount[0] += 1 }
                if team == Team.blue.rawValue { level.teamVotingClientCount[1] += 1 }
            }
            if level.firstFollowed == -1 {
                level.firstFollowed = Int32(number)
            } else if level.secondFollowed == -1 {
                level.secondFollowed = Int32(number)
            }
        }
    }

    /// Returns the score of the client at a place in the ranks, or ``scoreNotPresent`` past the last.
    ///
    /// - Parameter index: The place, from 0.
    /// - Returns: The score.
    private func rankedScore(_ index: Int) -> Int32 {
        index < level.connectedClientCount
            ? clients[Int(level.sortedClients[index])].playerState[.score] : Self.scoreNotPresent
    }

    /// Sets each playing client's rank from its place in the sorted list, marking ties (the free-for-all part of
    /// `CalculateRanks`, `g_main.c`).
    ///
    /// - Parameter isSinglePlayer: Whether the game is single player, where a lone player is always tied.
    private mutating func rankPlayers(isSinglePlayer: Bool) {
        var rank: Int32 = -1
        var score: Int32 = 0
        for index in 0..<level.playingClientCount {
            let number = Int(level.sortedClients[index])
            let newScore = clients[number].playerState[.score]
            if index == 0 || newScore != score {
                rank = Int32(index)
                clients[number].playerState[.rank] = rank
            } else {
                clients[Int(level.sortedClients[index - 1])].playerState[.rank] = rank | Self.rankTiedFlag
                clients[number].playerState[.rank] = rank | Self.rankTiedFlag
            }
            score = newScore
            if isSinglePlayer && level.playingClientCount == 1 {
                clients[number].playerState[.rank] = rank | Self.rankTiedFlag
            }
        }
    }

    /// Sends the scoreboard to every connected client (`SendScoreboardMessageToAllClients`, `g_main.c`).
    ///
    /// - Throws: `EngineError` when the server stops the module.
    mutating func sendScoreboardToAll() throws(EngineError) {
        for number in 0..<level.maximumClients where clients[number].persistent.connection == .connected {
            try sendScoreboard(to: number)
        }
    }

    /// Starts the intermission: everyone is moved to its view, and the dead respawn first (`BeginIntermission`,
    /// `g_main.c`).
    ///
    /// - Throws: `EngineError` when the server stops the module or there is no free entity for the podium.
    mutating func beginIntermission() throws(EngineError) {
        guard level.intermissionTime == 0 else { return }
        let gameType = variable(.gameType).integer
        if gameType == GameType.tournament.rawValue { try adjustTournamentScores() }
        level.intermissionTime = level.time
        try findIntermissionPoint()
        if gameType == GameType.singlePlayer.rawValue {
            try updateTournamentInformation()
            try spawnPodium()
        }
        for number in 0..<level.maximumClients where entities[number].isInUse {
            if entities[number].health <= 0 { try respawn(number) }
            moveToIntermission(number)
        }
        try sendScoreboardToAll()
    }

    /// Moves a player to the intermission's view, and makes its entity show nothing (`MoveClientToIntermission`,
    /// `g_main.c`).
    ///
    /// - Parameter number: The player's entity.
    mutating func moveToIntermission(_ number: Int) {
        guard let client = entities[number].client else { return }
        if clients[client].session.spectatorState == SpectatorState.following.rawValue { stopFollowing(number) }
        entities[number].state.origin = level.intermissionOrigin
        clients[client].playerState.origin = level.intermissionOrigin
        clients[client].playerState.viewAngles = level.intermissionAngles
        clients[client].playerState.movementType = MovementType.intermission.rawValue
        clients[client].playerState.powerups = SIMD16()
        clients[client].playerState.entityFlags = 0
        entities[number].state.entityFlags = 0
        entities[number].state.entityType = EntityType.general.rawValue
        entities[number].state.modelIndex = 0
        entities[number].state.loopSound = 0
        entities[number].state.event = 0
        entities[number].shared.contents = 0
    }
}
