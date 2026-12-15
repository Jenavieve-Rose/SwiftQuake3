// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeGame {
    /// Returns the client that leads a team (`TeamLeader`, `g_client.c`).
    ///
    /// - Parameter team: The team, by `team_t` number.
    /// - Returns: The first connected client on the team marked as its leader, or `nil` when there is none.
    func teamLeader(of team: Int32) -> Int? {
        (0..<max(level.maximumClients, 0)).first {
            clients[$0].persistent.connection != .disconnected && clients[$0].session.team == team
                && clients[$0].session.teamLeader != 0
        }
    }

    /// Makes a client the leader of its team, telling the team, unless it left or changed team
    /// (`SetLeader`, `g_main.c`).
    ///
    /// Every client whose leadership changes sends its user info again, so the scoreboard shows it.
    ///
    /// ```swift
    /// try game.setLeader(of: Team.red.rawValue, to: 0)
    /// ```
    ///
    /// - Parameters:
    ///   - team: The team, by `team_t` number.
    ///   - client: The new leader; a number outside the client slots is ignored.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func setLeader(of team: Int32, to client: Int) throws(EngineError) {
        guard clients.indices.contains(client) else { return }
        let name = clients[client].persistent.netName
        if clients[client].persistent.connection == .disconnected {
            return try printTeam(team, QVMFormat.format("print \"%s is not connected\n\"", .string(name)))
        }
        if clients[client].session.team != team {
            return try printTeam(team, QVMFormat.format("print \"%s is not on the team anymore\n\"", .string(name)))
        }
        for other in 0..<max(level.maximumClients, 0)
        where clients[other].session.team == team && clients[other].session.teamLeader != 0 {
            clients[other].session.teamLeader = 0
            try takeUserInformation(of: other)
        }
        clients[client].session.teamLeader = 1
        try takeUserInformation(of: client)
        try printTeam(team, QVMFormat.format("print \"%s is the new team leader\n\"", .string(name)))
    }

    /// Makes sure a team someone left still has a leader, preferring a person to a bot (`CheckTeamLeader`,
    /// `g_main.c`).
    ///
    /// When the team has none, id marks its first person, then also its first member whoever it is, so a team
    /// whose first member is a bot can end up with two leaders; that is kept. No user info is sent.
    ///
    /// - Parameter team: The team, by `team_t` number.
    mutating func checkTeamLeader(of team: Int32) {
        let members = (0..<max(level.maximumClients, 0)).filter { clients[$0].session.team == team }
        guard !members.contains(where: { clients[$0].session.teamLeader != 0 }) else { return }
        if let person = members.first(where: { !entities[$0].shared.serverFlags.contains(.bot) }) {
            clients[person].session.teamLeader = 1
        }
        if let first = members.first { clients[first].session.teamLeader = 1 }
    }

    /// Sends a server command to every client on a team (`PrintTeam`, `g_main.c`).
    ///
    /// - Parameters:
    ///   - team: The team, by `team_t` number.
    ///   - command: The command.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func printTeam(_ team: Int32, _ command: String) throws(EngineError) {
        for client in 0..<max(level.maximumClients, 0) where clients[client].session.team == team {
            try services.sendServerCommand(command, to: client, in: &self)
        }
    }
}
