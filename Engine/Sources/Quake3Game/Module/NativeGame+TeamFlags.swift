// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// A team announcement that every client plays (`global_team_sound_t`, `bg_public.h`).
    enum TeamSound: Int32 {
        /// The red team captured the blue flag (`GTS_RED_CAPTURE`).
        case redCapture = 0

        /// The blue team captured the red flag (`GTS_BLUE_CAPTURE`).
        case blueCapture = 1

        /// The red flag returned to its base (`GTS_RED_RETURN`).
        case redReturn = 2

        /// The blue flag returned to its base (`GTS_BLUE_RETURN`).
        case blueReturn = 3

        /// The red team took the blue flag (`GTS_RED_TAKEN`).
        case redTaken = 4

        /// The blue team took the red flag (`GTS_BLUE_TAKEN`).
        case blueTaken = 5

        /// The red team scored (`GTS_REDTEAM_SCORED`).
        case redScored = 8

        /// The blue team scored (`GTS_BLUETEAM_SCORED`).
        case blueScored = 9

        /// The red team took the lead (`GTS_REDTEAM_TOOK_LEAD`).
        case redTookLead = 10

        /// The blue team took the lead (`GTS_BLUETEAM_TOOK_LEAD`).
        case blueTookLead = 11

        /// The scores are level (`GTS_TEAMS_ARE_TIED`).
        case tied = 12
    }

    /// Clears the flags' state when a team game starts, and in capture the flag sets both flags at their bases
    /// and warns of a missing one (`G_CheckTeamItems`, `g_items.c`, and `Team_InitGame`, `g_team.c`).
    ///
    /// ```swift
    /// if variable(.gameType).integer >= GameType.team.rawValue { try initialiseTeamGame() }
    /// ```
    ///
    /// - Throws: `EngineError` when the server can't set the flags' configuration string.
    mutating func initialiseTeamGame() throws(EngineError) {
        teamGame = TeamGameState()
        guard variable(.gameType).integer == GameType.captureTheFlag.rawValue else { return }
        teamGame.redStatus = -1
        teamGame.blueStatus = -1
        try setFlagStatus(of: .red, to: .atBase)
        try setFlagStatus(of: .blue, to: .atBase)
        for (name, flag) in [("team_CTF_redflag", Powerup.redFlag), ("team_CTF_blueflag", .blueFlag)] {
            guard let index = GameItem.index(granting: flag), registeredItems[index] else {
                print("^3WARNING: No %s in map", .string(name))
                continue
            }
        }
    }

    /// Records where a team's flag is and, when that changed, tells every client (`Team_SetFlagStatus`,
    /// `g_team.c`).
    ///
    /// The configuration string holds a digit for each flag, red then blue: 0 at its base, 1 taken, 2 dropped.
    ///
    /// - Parameters:
    ///   - team: The flag's team; ``Team/free`` for the neutral flag.
    ///   - status: Where it is now.
    /// - Throws: `EngineError` when the server can't set the configuration string.
    mutating func setFlagStatus(of team: Team, to status: FlagStatus) throws(EngineError) {
        let old: Int32
        switch team {
        case .red: (old, teamGame.redStatus) = (teamGame.redStatus, status.rawValue)
        case .blue: (old, teamGame.blueStatus) = (teamGame.blueStatus, status.rawValue)
        case .free: (old, teamGame.neutralStatus) = (teamGame.neutralStatus, status.rawValue)
        case .spectator: return
        }
        guard old != status.rawValue else { return }
        // `ctfFlagStatusRemap` and `oneFlagStatusRemap`: a status of 2 or 3 never happens in capture the flag.
        let ctfDigits: [Character] = ["0", "1", "*", "*", "2"]
        // At the start the other flag's status is -1, which id looks up before the table; the port writes `?`, and
        // the next call replaces the string (Reference/DIFFERENCES.md).
        let digit = { (status: Int32) in ctfDigits.indices.contains(Int(status)) ? ctfDigits[Int(status)] : "?" }
        let text: String
        if variable(.gameType).integer == GameType.captureTheFlag.rawValue {
            text = String([digit(teamGame.redStatus), digit(teamGame.blueStatus)])
        } else {
            text = String(teamGame.neutralStatus)
        }
        try services.setConfigurationString(text, at: GameConfigurationStrings.flagStatus, in: &self)
    }

    /// Marks a team's flag as dropped when it falls from its carrier (`Team_CheckDroppedItem`, `g_team.c`).
    ///
    /// - Parameter number: The dropped item.
    /// - Throws: `EngineError` as ``setFlagStatus(of:to:)`` does.
    mutating func checkDroppedFlag(_ number: Int) throws(EngineError) {
        guard let index = entities[number].item else { return }
        switch Int(GameItem.all[index].tag) {
        case Powerup.redFlag.rawValue: try setFlagStatus(of: .red, to: .dropped)
        case Powerup.blueFlag.rawValue: try setFlagStatus(of: .blue, to: .dropped)
        case Powerup.neutralFlag.rawValue: try setFlagStatus(of: .free, to: .dropped)
        default: break
        }
    }

    /// Frees every dropped copy of a team's flag and brings back the one at its base (`Team_ResetFlag`,
    /// `g_team.c`).
    ///
    /// - Parameter team: The flag's team; ``Team/free`` for the neutral flag.
    /// - Returns: The flag at its base, or `nil` when the map has none.
    /// - Throws: `EngineError` when the server can't unlink, link or set the flags' status.
    @discardableResult
    mutating func resetFlag(of team: Team) throws(EngineError) -> Int? {
        let name: String
        switch team {
        case .red: name = "team_CTF_redflag"
        case .blue: name = "team_CTF_blueflag"
        case .free: name = "team_CTF_neutralflag"
        case .spectator: return nil
        }
        var atBase: Int?
        var current: Int?
        while let flag = find(name, after: current, in: \.classname) {
            current = flag
            if entities[flag].flags & Self.droppedItemFlag != 0 {
                try freeEntity(flag)
            } else {
                atBase = flag
                try respawnItem(flag)
            }
        }
        try setFlagStatus(of: team, to: .atBase)
        return atBase
    }

    /// Brings both flags of a capture-the-flag game back to their bases (`Team_ResetFlags`, `g_team.c`).
    ///
    /// - Throws: `EngineError` as ``resetFlag(of:)`` does.
    mutating func resetFlags() throws(EngineError) {
        guard variable(.gameType).integer == GameType.captureTheFlag.rawValue else { return }
        try resetFlag(of: .red)
        try resetFlag(of: .blue)
    }

    /// Plays a team announcement to everyone, from where an entity is.
    ///
    /// - Parameters:
    ///   - sound: The announcement.
    ///   - number: The entity it comes from.
    /// - Throws: `EngineError` when there is no free entity for it.
    mutating func announce(_ sound: TeamSound, from number: Int) throws(EngineError) {
        let event = try spawnTemporaryEntity(at: entities[number].state.position.base, event: .globalTeamSound)
        entities[event].state.eventParameter = sound.rawValue
        entities[event].shared.serverFlags.insert(.broadcast)
    }

    /// Announces that a team's flag returned (`Team_ReturnFlagSound`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - number: The flag at its base, or `nil`, which prints a warning instead.
    ///   - team: The flag's team.
    /// - Throws: `EngineError` when there is no free entity for the announcement.
    mutating func announceReturn(from number: Int?, team: Team) throws(EngineError) {
        guard let number else { return print("Warning:  NULL passed to Team_ReturnFlagSound\n") }
        try announce(team == .blue ? .redReturn : .blueReturn, from: number)
    }

    /// Announces that a team took the enemy flag, unless that team last took it less than 10 seconds ago and it
    /// hasn't been back to its base since (`Team_TakeFlagSound`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - number: The flag that was taken.
    ///   - team: The flag's team.
    /// - Throws: `EngineError` when there is no free entity for the announcement.
    mutating func announceTaking(from number: Int, team: Team) throws(EngineError) {
        switch team {
        case .red:
            if teamGame.blueStatus != FlagStatus.atBase.rawValue && teamGame.blueTakenTime > level.time &- 10000 {
                return
            }
            teamGame.blueTakenTime = level.time
        case .blue:
            if teamGame.redStatus != FlagStatus.atBase.rawValue && teamGame.redTakenTime > level.time &- 10000 {
                return
            }
            teamGame.redTakenTime = level.time
        default: break
        }
        try announce(team == .blue ? .redTaken : .blueTaken, from: number)
    }

    /// Brings a team's flag back to its base, announcing it to everyone (`Team_ReturnFlag`, `g_team.c`).
    ///
    /// - Parameter team: The flag's team; ``Team/free`` for the neutral flag.
    /// - Throws: `EngineError` when the server stops the module or there is no free entity.
    mutating func returnFlag(of team: Team) throws(EngineError) {
        try announceReturn(from: try resetFlag(of: team), team: team)
        if team == .free {
            try printMessage("The flag has returned!\n", to: nil)
        } else {
            try printMessage(QVMFormat.format("The %s flag has returned!\n", .string(teamName(team))), to: nil)
        }
    }

    /// Returns the flag that a team item is, in place of freeing it (`Team_FreeEntity`, `g_team.c`).
    ///
    /// - Parameter number: The item.
    /// - Throws: `EngineError` as ``returnFlag(of:)`` does.
    mutating func freeTeamItem(_ number: Int) throws(EngineError) {
        guard let index = entities[number].item else { return }
        switch Int(GameItem.all[index].tag) {
        case Powerup.redFlag.rawValue: try returnFlag(of: .red)
        case Powerup.blueFlag.rawValue: try returnFlag(of: .blue)
        case Powerup.neutralFlag.rawValue: try returnFlag(of: .free)
        default: break
        }
    }

    /// Returns a dropped flag that has lain too long, or that a door crushed, without the message
    /// (`Team_DroppedFlagThink`, `g_team.c`).
    ///
    /// - Parameter number: The dropped flag.
    /// - Throws: `EngineError` as ``resetFlag(of:)`` does.
    mutating func returnDroppedFlag(_ number: Int) throws(EngineError) {
        var team = Team.free
        if let index = entities[number].item {
            switch Int(GameItem.all[index].tag) {
            case Powerup.redFlag.rawValue: team = .red
            case Powerup.blueFlag.rawValue: team = .blue
            default: break
            }
        }
        try announceReturn(from: try resetFlag(of: team), team: team)
    }

    /// Returns a team's name in capitals: `RED`, `BLUE`, `SPECTATOR` or `FREE` (`TeamName`, `g_team.c`).
    ///
    /// - Parameter team: The team.
    /// - Returns: Its name.
    func teamName(_ team: Team) -> String {
        switch team {
        case .red: "RED"
        case .blue: "BLUE"
        case .spectator: "SPECTATOR"
        case .free: "FREE"
        }
    }

    /// Prints a message on one client's console or everyone's, with its double quotes made single (`PrintMsg`,
    /// `g_team.c`).
    ///
    /// - Parameters:
    ///   - message: The message, already formatted.
    ///   - client: The client, or `nil` for everyone.
    /// - Throws: `EngineError.drop` when the message is over 1,024 bytes, as id's `G_Error`, and `EngineError`
    ///   when the server stops the module.
    mutating func printMessage(_ message: String, to client: Int?) throws(EngineError) {
        if message.gameBytes.count > 1024 { throw .drop("PrintMsg overrun") }
        let text = String(gameBytes: message.gameBytes.map { $0 == UInt8(ascii: "\"") ? UInt8(ascii: "'") : $0 })
        try services.sendServerCommand(QVMFormat.format("print \"%s\"", .string(text)), to: client, in: &self)
    }
}
