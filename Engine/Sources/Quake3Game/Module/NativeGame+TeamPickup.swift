// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The points for a capture (`CTF_CAPTURE_BONUS`, `g_team.h`), and those that follow, are the base game's,
    /// not *Team Arena*'s larger ones.
    static let captureBonus: Int32 = 5

    /// The points each team-mate of the capturer gets (`CTF_TEAM_BONUS`).
    static let teamCaptureBonus: Int32 = 0

    /// The points for returning a dropped flag (`CTF_RECOVERY_BONUS`).
    static let recoveryBonus: Int32 = 1

    /// The points for taking the enemy flag (`CTF_FLAG_BONUS`).
    static let flagBonus: Int32 = 0

    /// The points for a return shortly before a capture (`CTF_RETURN_FLAG_ASSIST_BONUS`).
    static let returnAssistBonus: Int32 = 1

    /// The points for fragging the enemy carrier shortly before a capture (`CTF_FRAG_CARRIER_ASSIST_BONUS`).
    static let carrierFragAssistBonus: Int32 = 2

    /// How long a return or a carrier frag counts towards an assist, in milliseconds
    /// (`CTF_RETURN_FLAG_ASSIST_TIMEOUT` and `CTF_FRAG_CARRIER_ASSIST_TIMEOUT`).
    static let assistTimeout: Float = 10000

    /// Lets a player touch a flag: its own team's returns it or captures with it, the enemy's is taken
    /// (`Pickup_Team`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - number: The flag.
    ///   - other: The player.
    /// - Returns: 0 when the flag stays, -1 when it is taken and doesn't come back by itself.
    /// - Throws: `EngineError` when the server stops the module or there is no free entity.
    mutating func pickUpTeamItem(_ number: Int, by other: Int) throws(EngineError) -> Int32 {
        guard let client = entities[other].client else { return 0 }
        let team: Team
        switch entities[number].classname {
        case "team_CTF_redflag": team = .red
        case "team_CTF_blueflag": team = .blue
        default:
            try printMessage("Don't know what team the flag is on.\n", to: other)
            return 0
        }
        if team.rawValue == clients[client].session.team { return try touchOwnFlag(number, by: other, team: team) }
        return try touchEnemyFlag(number, by: other, team: team)
    }

    /// Returns a dropped flag to its base, or, when the player carries the enemy flag, captures it
    /// (`Team_TouchOurFlag`, `g_team.c`).
    ///
    /// A capture scores for the player's team, gives the capturer its award, gives assists to team-mates who
    /// returned the flag or fragged the enemy carrier in the last 10 seconds, and brings both flags home.
    ///
    /// - Parameters:
    ///   - number: The flag.
    ///   - other: The player.
    ///   - team: The flag's team, which is the player's.
    /// - Returns: 0, as the flag never respawns by itself.
    /// - Throws: `EngineError` when the server stops the module or there is no free entity.
    private mutating func touchOwnFlag(_ number: Int, by other: Int, team: Team) throws(EngineError) -> Int32 {
        guard let client = entities[other].client else { return 0 }
        let name = clients[client].persistent.netName
        let origin = entities[number].shared.origin
        if entities[number].flags & Self.droppedItemFlag != 0 {
            try printMessage(
                QVMFormat.format("%s^7 returned the %s flag!\n", .string(name), .string(teamName(team))), to: nil)
            try addScore(to: other, at: origin, Self.recoveryBonus)
            clients[client].persistent.teamState.flagRecoveries &+= 1
            clients[client].persistent.teamState.lastFlagReturnTime = Float(level.time)
            try announceReturn(from: try resetFlag(of: team), team: team)
            return 0
        }
        let enemyFlag = Int((clients[client].session.team == Team.red.rawValue ? Powerup.blueFlag : .redFlag).rawValue)
        guard clients[client].playerState.powerups[enemyFlag] != 0 else { return 0 }
        let enemy: Team = team == .red ? .blue : team == .blue ? .red : team
        try printMessage(
            QVMFormat.format("%s^7 captured the %s flag!\n", .string(name), .string(teamName(enemy))), to: nil)
        clients[client].playerState.powerups[enemyFlag] = 0
        teamGame.lastFlagCapture = Float(level.time)
        teamGame.lastCaptureTeam = team.rawValue
        try addTeamScore(at: entities[number].state.position.base, team: clients[client].session.team, 1)
        forceGesture(of: clients[client].session.team)
        clients[client].persistent.teamState.captures &+= 1
        award(.captureAward, to: client)
        clients[client].playerState[.captures] &+= 1
        try addScore(to: other, at: origin, Self.captureBonus)
        try announce(team == .blue ? .blueCapture : .redCapture, from: number)
        try rewardCaptureTeam(of: other, at: origin)
        try resetFlags()
        try calculateRanks()
        return 0
    }

    /// Gives the capturer's team-mates their bonus and assists, and makes the enemy forget hurting the carrier
    /// (the loop of `Team_TouchOurFlag`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - capturer: The capturing player's entity.
    ///   - origin: Where the scores show.
    /// - Throws: `EngineError` as ``addScore(to:at:_:)`` does.
    private mutating func rewardCaptureTeam(of capturer: Int, at origin: Vector3) throws(EngineError) {
        guard let capturing = entities[capturer].client else { return }
        let team = clients[capturing].session.team
        for player in 0..<max(level.maximumClients, 0) where entities[player].isInUse {
            guard let client = entities[player].client else { continue }
            if clients[client].session.team != team {
                clients[client].persistent.teamState.lastCarrierHurtTime = -5
                continue
            }
            if player != capturer { try addScore(to: player, at: origin, Self.teamCaptureBonus) }
            let state = clients[client].persistent.teamState
            if state.lastFlagReturnTime + Self.assistTimeout > Float(level.time) {
                try addScore(to: player, at: origin, Self.returnAssistBonus)
            } else if state.lastCarrierFragTime + Self.assistTimeout > Float(level.time) {
                try addScore(to: player, at: origin, Self.carrierFragAssistBonus)
            } else {
                continue
            }
            clients[capturing].persistent.teamState.assists &+= 1
            clients[client].playerState[.assistCount] &+= 1
            award(.assistAward, to: client)
        }
    }

    /// Lets a player take the enemy flag, which it carries until it dies or captures (`Team_TouchEnemyFlag`,
    /// `g_team.c`).
    ///
    /// - Parameters:
    ///   - number: The flag.
    ///   - other: The player.
    ///   - team: The flag's team.
    /// - Returns: -1: the flag doesn't come back by itself, and a dropped one goes once its event is sent.
    /// - Throws: `EngineError` when the server stops the module or there is no free entity.
    private mutating func touchEnemyFlag(_ number: Int, by other: Int, team: Team) throws(EngineError) -> Int32 {
        guard let client = entities[other].client else { return 0 }
        let name = clients[client].persistent.netName
        try printMessage(QVMFormat.format("%s^7 got the %s flag!\n", .string(name), .string(teamName(team))), to: nil)
        let flag = team == .red ? Powerup.redFlag : .blueFlag
        clients[client].playerState.powerups[Int(flag.rawValue)] = Int32.max
        try setFlagStatus(of: team, to: .taken)
        try addScore(to: other, at: entities[number].shared.origin, Self.flagBonus)
        clients[client].persistent.teamState.flagTakenTime = Float(level.time)
        try announceTaking(from: number, team: team)
        return -1
    }

    /// Adds to a team's score in a capture-the-flag game, announcing whether that ties the scores, takes the
    /// lead, or only scores (`AddTeamScore`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - origin: Where the announcement comes from.
    ///   - team: The team, by `team_t` number.
    ///   - score: The points.
    /// - Throws: `EngineError` when there is no free entity for the announcement.
    mutating func addTeamScore(at origin: Vector3, team: Int32, _ score: Int32) throws(EngineError) {
        let event = try spawnTemporaryEntity(at: origin, event: .globalTeamSound)
        entities[event].shared.serverFlags.insert(.broadcast)
        let isRed = team == Team.red.rawValue
        let own = level.teamScores[Int(isRed ? Team.red.rawValue : Team.blue.rawValue)]
        let other = level.teamScores[Int(isRed ? Team.blue.rawValue : Team.red.rawValue)]
        let sound: TeamSound
        if own &+ score == other {
            sound = .tied
        } else if own <= other && own &+ score > other {
            sound = isRed ? .redTookLead : .blueTookLead
        } else {
            sound = isRed ? .redScored : .blueScored
        }
        entities[event].state.eventParameter = sound.rawValue
        level.teamScores[Int(team)] &+= score
    }

    /// Makes every bot on a team gesture with its next command (`Team_ForceGesture`, `g_team.c`).
    ///
    /// - Parameter team: The team, by `team_t` number.
    mutating func forceGesture(of team: Int32) {
        for number in 0..<Self.clientLimit where entities[number].isInUse {
            guard let client = entities[number].client, clients[client].session.team == team else { continue }
            entities[number].flags |= Self.forceGestureFlag
        }
    }
}
