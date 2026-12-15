// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The flag that keeps monsters from noticing an entity (`FL_NOTARGET`, `g_local.h`).
    static let noTargetFlag: Int32 = 0x20

    /// Runs a command a client sent (`ClientCommand`, `g_cmds.c`).
    ///
    /// Chat, voice and `score` work at any time; in the intermission anything else is said to everyone, the
    /// command's name included. A command the module doesn't know is answered with `unknown cmd`.
    ///
    /// ```swift
    /// try game.runClientCommand(0)   // after the server set the arguments to "say hello"
    /// ```
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module, and `EngineError.drop` for `stats`, which needs
    ///   Phase 14's bot library.
    mutating func runClientCommand(_ number: Int) throws(EngineError) {
        guard entities[number].client != nil else { return }
        let command = argument(0, capacity: Self.tokenCapacity)
        switch command.lowercasedASCII {
        case "say": return try runSay(number, mode: .all, includesCommand: false)
        case "say_team": return try runSay(number, mode: .team, includesCommand: false)
        case "tell": return try runTell(number)
        case "vsay": return try runVoice(number, mode: .all, isVoiceOnly: false)
        case "vsay_team": return try runVoice(number, mode: .team, isVoiceOnly: false)
        case "vtell": return try runVoiceTell(number, isVoiceOnly: false)
        case "vosay": return try runVoice(number, mode: .all, isVoiceOnly: true)
        case "vosay_team": return try runVoice(number, mode: .team, isVoiceOnly: true)
        case "votell": return try runVoiceTell(number, isVoiceOnly: true)
        case "vtaunt": return try runVoiceTaunt(number)
        case "score": return try sendScoreboard(to: number)
        default: break
        }
        if level.intermissionTime != 0 { return try runSay(number, mode: .all, includesCommand: true) }
        switch command.lowercasedASCII {
        case "give": try runGive(number)
        case "god": try toggle(Self.godModeFlag, of: number, named: "godmode")
        case "notarget": try toggle(Self.noTargetFlag, of: number, named: "notarget")
        case "noclip": try toggleNoClip(number)
        case "kill": try runKill(number)
        case "teamtask": try runTeamTask(number)
        case "levelshot": try runLevelShot(number)
        case "follow": try runFollow(number)
        case "follownext": try cycleFollowing(number, step: 1)
        case "followprev": try cycleFollowing(number, step: -1)
        case "team": try runTeam(number)
        case "where":
            let text = vectorText(entities[number].state.origin)
            try services.sendServerCommand(QVMFormat.format("print \"%s\n\"", .string(text)), to: number, in: &self)
        case "callvote": try runCallVote(number)
        case "vote": try runVote(number)
        case "callteamvote": try runCallTeamVote(number)
        case "teamvote": try runTeamVote(number)
        case "gc": try runTeamOrder(number)
        case "setviewpos": try runSetViewPosition(number)
        case "stats": throw .drop("The bot library comes in Phase 14: stats")
        default:
            let text = QVMFormat.format("print \"unknown cmd %s\n\"", .string(command))
            try services.sendServerCommand(text, to: number, in: &self)
        }
    }

    /// Returns `true` if cheats are on and the client is alive; otherwise, `false` after telling it why
    /// (`CheatsOk`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Returns: Whether a cheat may run.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func cheatsAllowed(for number: Int) throws(EngineError) -> Bool {
        if variable(.cheats).integer == 0 {
            try services.sendServerCommand("print \"Cheats are not enabled on this server.\n\"", to: number, in: &self)
            return false
        }
        if entities[number].health <= 0 {
            try services.sendServerCommand("print \"You must be alive to use this command.\n\"", to: number, in: &self)
            return false
        }
        return true
    }

    /// Runs `god` or `notarget`: turns an entity flag over and says which way it went (`Cmd_God_f` and
    /// `Cmd_Notarget_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - flag: The flag.
    ///   - number: The client's entity.
    ///   - name: The word the reply starts with.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func toggle(_ flag: Int32, of number: Int, named name: String) throws(EngineError) {
        guard try cheatsAllowed(for: number) else { return }
        entities[number].flags ^= flag
        let state = entities[number].flags & flag == 0 ? "OFF" : "ON"
        try services.sendServerCommand("print \"\(name) \(state)\n\"", to: number, in: &self)
    }

    /// Runs `noclip`: lets the player fly through walls, or stops it (`Cmd_Noclip_f`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func toggleNoClip(_ number: Int) throws(EngineError) {
        guard try cheatsAllowed(for: number), let client = entities[number].client else { return }
        let message = clients[client].isNoClipping ? "noclip OFF\n" : "noclip ON\n"
        clients[client].isNoClipping.toggle()
        try services.sendServerCommand("print \"\(message)\"", to: number, in: &self)
    }

    /// Runs `kill`: a living player dies (`Cmd_Kill_f`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` as ``killPlayer(_:inflictor:attacker:method:)`` does.
    private mutating func runKill(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client, clients[client].session.team != Team.spectator.rawValue,
            entities[number].health > 0
        else { return }
        try killForChange(number, health: -999)
    }

    /// Kills a player by its own hand, god mode or not, as `kill` and a change of team do.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - health: The health it dies with: -999 for `kill`, which gibs it, and 0 for a change of team.
    /// - Throws: `EngineError` as ``killPlayer(_:inflictor:attacker:method:)`` does.
    mutating func killForChange(_ number: Int, health: Int32) throws(EngineError) {
        entities[number].flags &= ~Self.godModeFlag
        entities[number].health = health
        if let client = entities[number].client { clients[client].playerState[.health] = health }
        try killPlayer(number, inflictor: number, attacker: number, method: .suicide)
    }

    /// Runs `teamtask`: stores the task in the client's user information (`Cmd_TeamTask_f`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func runTeamTask(_ number: Int) throws(EngineError) {
        guard services.argumentCount == 2, let client = entities[number].client else { return }
        let task = QVMLibrary.integer(from: argument(1, capacity: Self.tokenCapacity))
        var information = try InfoString(try services.userInfo(of: client))
        do {
            try information.setValue(QVMFormat.format("%d", .integer(task)), forKey: "teamtask")
        } catch {
            print("%s", .string(error.message))
        }
        try services.setUserInfo(information.text, of: client)
        try takeUserInformation(of: client)
    }

    /// Runs `levelshot`: starts the intermission at once and has the client take the level's picture
    /// (`Cmd_LevelShot_f`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` as ``beginIntermission()`` does.
    private mutating func runLevelShot(_ number: Int) throws(EngineError) {
        guard try cheatsAllowed(for: number) else { return }
        if variable(.gameType).integer != 0 {
            try services.sendServerCommand("print \"Must be in g_gametype 0 for levelshot\n\"", to: number, in: &self)
            return
        }
        try beginIntermission()
        try services.sendServerCommand("clientLevelShot", to: number, in: &self)
    }
}
