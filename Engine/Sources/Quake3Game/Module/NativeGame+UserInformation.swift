// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Takes a client's new user info: its name, handicap, model and colours, and writes the part others see
    /// to its player configuration string (`ClientUserinfoChanged`, `g_client.c`).
    ///
    /// A connected player who changes name is announced. Malformed user info becomes `\name\badinfo`.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the server stops the module, or the log can't be written.
    mutating func takeUserInformation(of client: Int) throws(EngineError) {
        var info = try services.userInfo(of: client)
        if !InfoString.isValid(info) { info = "\\name\\badinfo" }
        let value = { (key: String) in Self.value(of: key, in: info) }
        if value("ip") == "localhost" { clients[client].persistent.isLocal = true }
        clients[client].persistent.predictsItemPickup = QVMLibrary.integer(from: value("cg_predictItems")) != 0
        let oldName = clients[client].persistent.netName
        clients[client].persistent.netName = Self.cleanName(value("name"))
        let session = clients[client].session
        if session.team == Team.spectator.rawValue && session.spectatorState == SpectatorState.scoreboard.rawValue {
            clients[client].persistent.netName = "scoreboard"
        }
        let name = clients[client].persistent.netName
        if clients[client].persistent.connection == .connected && oldName != name {
            let text = QVMFormat.format("print \"%s^7 renamed to %s\n\"", .string(oldName), .string(name))
            try services.sendServerCommand(text, to: nil, in: &self)
        }
        var health = QVMLibrary.integer(from: value("handicap"))
        if health < 1 || health > 100 { health = 100 }
        clients[client].persistent.maximumHealth = health
        clients[client].playerState[.maximumHealth] = health
        let overlay = value("teamoverlay")
        clients[client].persistent.wantsTeamInformation = overlay.isEmpty || QVMLibrary.integer(from: overlay) != 0
        let text = playerConfiguration(of: client, from: info)
        try services.setConfigurationString(text, at: GameConfigurationStrings.players + client, in: &self)
        try logPrint("ClientUserinfoChanged: %i %s\n", .integer(Int32(client)), .string(text))
    }

    /// Returns a client's player configuration string: what other players see of its user info, with its team,
    /// handicap, wins, losses and team role (the end of `ClientUserinfoChanged`, `g_client.c`).
    ///
    /// A bot's string has its skill and the team it asks for; a person's has its own team colours instead.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - info: Its user info, already checked.
    /// - Returns: The string, such as `n\Alice\t\0\model\sarge…`.
    private func playerConfiguration(of client: Int, from info: String) -> String {
        let value = { (key: String) in Self.value(of: key, in: info) }
        let session = clients[client].session
        let name = clients[client].persistent.netName
        let health = clients[client].persistent.maximumHealth
        let isTeamGame = variable(.gameType).integer >= GameType.team.rawValue
        let path = { (key: String) in String(gameBytes: Array(value(key).gameBytes.prefix(Self.pathCapacity - 1))) }
        let model = path(isTeamGame ? "team_model" : "model")
        let headModel = path(isTeamGame ? "team_headmodel" : "headmodel")
        let isBot = entities[client].shared.serverFlags.contains(.bot)
        var team = session.team
        if isTeamGame && isBot {
            let wanted = value("team")
            if wanted.matchesIgnoringCase("red") || wanted.matchesIgnoringCase("r") {
                team = Team.red.rawValue
            } else if wanted.matchesIgnoringCase("blue") || wanted.matchesIgnoringCase("b") {
                team = Team.blue.rawValue
            } else {
                team = pickTeam(ignoring: client).rawValue
            }
        }
        // id's `ForceClientSkin` calls here are commented out: the client picks the team skin.
        let teamTask = QVMLibrary.integer(from: value("teamtask"))
        let common: [QVMArgument] = [.integer(health), .integer(session.wins), .integer(session.losses)]
        return
            isBot
            ? QVMFormat.format(
                "n\\%s\\t\\%i\\model\\%s\\hmodel\\%s\\c1\\%s\\c2\\%s\\hc\\%i\\w\\%i\\l\\%i\\skill\\%s\\tt\\%d\\tl\\%d",
                arguments: [.string(name), .integer(team), .string(model), .string(headModel)]
                    + [.string(value("color1")), .string(value("color2"))] + common
                    + [.string(value("skill")), .integer(teamTask), .integer(session.teamLeader)])
            : QVMFormat.format(
                "n\\%s\\t\\%i\\model\\%s\\hmodel\\%s\\g_redteam\\%s\\g_blueteam\\%s\\c1\\%s\\c2\\%s\\hc\\%i\\w\\%i"
                    + "\\l\\%i\\tt\\%d\\tl\\%d",
                arguments: [.string(name), .integer(session.team), .string(model), .string(headModel)]
                    + [.string(value("g_redteam")), .string(value("g_blueteam"))]
                    + [.string(value("color1")), .string(value("color2"))] + common
                    + [.integer(teamTask), .integer(session.teamLeader)])
    }
}
