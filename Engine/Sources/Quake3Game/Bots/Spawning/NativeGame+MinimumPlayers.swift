// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_bot.c (`G_AddRandomBot`, `G_RemoveRandomBot`, `G_CountHumanPlayers`, `G_CountBotPlayers`,
// `G_CheckMinimumPlayers`)

import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The milliseconds between checks of `bot_minplayers` (`10000` in `G_CheckMinimumPlayers`).
    static let minimumPlayersInterval: Int32 = 10000

    /// Returns the connected clients below `g_maxclients` that are bots or people, on a team or on any.
    ///
    /// - Parameters:
    ///   - isBot: Whether to list bots rather than people.
    ///   - team: The team, or `nil` for every team.
    /// - Returns: The client numbers, in order.
    private func connectedPlayers(bots isBot: Bool, team: Team?) -> [Int] {
        let limit = min(Int(variable(.maximumClients).integer), clients.count)
        return (0..<max(limit, 0)).filter { number in
            let client = clients[number]
            guard client.persistent.connection == .connected else { return false }
            let entity = Int(client.playerState.clientNumber)
            guard entities[entity].shared.serverFlags.contains(.bot) == isBot else { return false }
            return team.map { client.session.team == $0.rawValue } ?? true
        }
    }

    /// Returns the number of people playing on a team, or on any (`G_CountHumanPlayers`).
    ///
    /// - Parameter team: The team, or `nil` for every team.
    /// - Returns: The number.
    func countHumanPlayers(team: Team?) -> Int {
        connectedPlayers(bots: false, team: team).count
    }

    /// Returns the number of bots playing on a team, or on any, with the queued bots whose time came
    /// (`G_CountBotPlayers`).
    ///
    /// - Parameter team: The team, or `nil` for every team.
    /// - Returns: The number.
    func countBotPlayers(team: Team?) -> Int {
        let queued = bots.spawnQueue.filter { $0.spawnTime != 0 && $0.spawnTime <= level.time }.count
        return connectedPlayers(bots: true, team: team).count + queued
    }

    /// Queues an `addbot` for a random bot of the list that isn't playing on the team, at `g_spSkill`
    /// (`G_AddRandomBot`).
    ///
    /// - Parameter team: The team to join and to look on: ``Team/red`` or ``Team/blue``, ``Team/free`` for none.
    mutating func addRandomBot(team: Team) {
        let playing = connectedPlayers(bots: true, team: team).map { clients[$0].persistent.netName }
        let free = bots.botInfos.compactMap { information -> String? in
            let name = information.value(forKey: "name") ?? ""
            return playing.contains { name.matchesIgnoringCase($0) } ? nil : name
        }
        let number = Int(Int32(truncating: random.fraction() * Float(free.count)))
        guard !free.isEmpty else { return }
        // id counts down through the free bots and takes the one where the count reaches 0, the first for 0.
        let name = free[max(number, 1) - 1]
        let skill = QVMLibrary.float(from: String(gameBytes: services.variableText("g_spSkill").gameBytes.prefix(127)))
        let teamName = team == .red ? "red" : team == .blue ? "blue" : ""
        let netName = String(gameBytes: name.gameBytes.prefix(35)).withoutColourCodes
        let command = QVMFormat.format(
            "addbot %s %f %s %i\n", .string(netName), .float(skill), .string(teamName), .integer(0))
        services.executeConsoleText(command, timing: .insert)
    }

    /// Queues a `kick` for the first bot playing on a team, or on any, and returns whether there was one
    /// (`G_RemoveRandomBot`).
    ///
    /// - Parameter team: The team, or `nil` for every team.
    /// - Returns: `true` if a bot is kicked; otherwise, `false`.
    @discardableResult
    func removeRandomBot(team: Team?) -> Bool {
        guard let number = connectedPlayers(bots: true, team: team).first else { return false }
        let netName = clients[number].persistent.netName.withoutColourCodes
        services.executeConsoleText("kick \(netName)\n", timing: .insert)
        return true
    }

    /// Adds or kicks one bot on each side every ten seconds, to keep the players at `bot_minplayers`
    /// (`G_CheckMinimumPlayers`).
    ///
    /// Team games count each team, tournaments every player, free for all the free team; the minimum is kept
    /// below the slots there are. Nothing changes during the intermission.
    ///
    /// - Throws: `EngineError` when the variable can't be brought up to date.
    mutating func checkMinimumPlayers() throws(EngineError) {
        guard level.intermissionTime == 0 else { return }
        if bots.minimumPlayersCheckTime > level.time &- Self.minimumPlayersInterval { return }
        bots.minimumPlayersCheckTime = level.time
        try services.update(&bots.variables.minimumPlayers)
        var minimum = Int(bots.variables.minimumPlayers.integer)
        guard minimum > 0 else { return }
        let gameType = variable(.gameType).integer
        let slots = Int(variable(.maximumClients).integer)
        if gameType >= GameType.team.rawValue {
            if minimum >= slots / 2 { minimum = slots / 2 - 1 }
            for team in [Team.red, .blue] {
                let people = countHumanPlayers(team: team)
                let botCount = countBotPlayers(team: team)
                if people + botCount < minimum {
                    addRandomBot(team: team)
                } else if people + botCount > minimum && botCount != 0 {
                    removeRandomBot(team: team)
                }
            }
        } else if gameType == GameType.tournament.rawValue {
            if minimum >= slots { minimum = slots - 1 }
            let people = countHumanPlayers(team: nil)
            let botCount = countBotPlayers(team: nil)
            if people + botCount < minimum {
                addRandomBot(team: .free)
            } else if people + botCount > minimum && botCount != 0 {
                if !removeRandomBot(team: .spectator) { removeRandomBot(team: nil) }
            }
        } else if gameType == GameType.freeForAll.rawValue {
            if minimum >= slots { minimum = slots - 1 }
            let people = countHumanPlayers(team: .free)
            let botCount = countBotPlayers(team: .free)
            if people + botCount < minimum {
                addRandomBot(team: .free)
            } else if people + botCount > minimum && botCount != 0 {
                removeRandomBot(team: .free)
            }
        }
    }
}
