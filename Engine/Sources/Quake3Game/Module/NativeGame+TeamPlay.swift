// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The most team-mates the overlay lists (`TEAM_MAXOVERLAY`, `bg_public.h`).
    static let overlayLimit = 32

    /// The most team spawn points a choice is made from (`MAX_TEAM_SPAWN_POINTS`, `g_team.c`).
    static let teamSpawnPointLimit = 32

    /// Returns the nearest `target_location` that a player's origin can see (`Team_GetLocation`, `g_team.c`).
    ///
    /// A later location as near as the best so far takes its place.
    ///
    /// - Parameter number: The player's entity.
    /// - Returns: The location, or `nil` when none is in view.
    /// - Throws: `EngineError` when the server can't test visibility.
    func location(of number: Int) throws(EngineError) -> Int? {
        let origin = entities[number].shared.origin
        var best: Int?
        var bestDistance: Float = 3 * 8192 * 8192
        var next = level.locationHead
        while let location = next {
            next = entities[location].nextTrain
            let gap = origin - entities[location].shared.origin
            let distance = gap.x * gap.x + gap.y * gap.y + gap.z * gap.z
            if distance > bestDistance { continue }
            if try !services.canSee(entities[location].shared.origin, from: origin, ignoringPortals: false) {
                continue
            }
            bestDistance = distance
            best = location
        }
        return best
    }

    /// Returns the name of the location a player is at, coloured by the location's `count` when it has one,
    /// for a team chat line (`Team_GetLocationMsg`, `g_team.c`).
    ///
    /// A `count` outside 0 to 7 is clamped, and the location keeps the clamped value, as id's does.
    ///
    /// - Parameter number: The player's entity.
    /// - Returns: The text, at most 63 bytes, or `nil` when the player is at no location.
    /// - Throws: `EngineError` when the server can't test visibility.
    mutating func locationText(of number: Int) throws(EngineError) -> String? {
        guard let best = try location(of: number) else { return nil }
        let message = QVMArgument.string(entities[best].message ?? "")
        guard entities[best].count != 0 else { return formatted(capacity: 64, "%s", message) }
        entities[best].count = min(max(entities[best].count, 0), 7)
        let colour = QVMArgument.integer(entities[best].count &+ Int32(UInt8(ascii: "0")))
        return formatted(capacity: 64, "%c%c%s^7", .integer(Int32(UInt8(ascii: "^"))), colour, message)
    }

    /// Chooses a spawn point of a capture-the-flag team at random among those no player stands on
    /// (`SelectRandomTeamSpawnPoint`, `g_team.c`).
    ///
    /// A player starting the game uses its team's `team_CTF_*player` points, and one respawning its
    /// `team_CTF_*spawn` points.
    ///
    /// - Parameters:
    ///   - team: The player's team, by `team_t` number.
    ///   - phase: Whether the player is starting the game.
    /// - Returns: The spawn point; the first of its kind when all are taken; `nil` when the map has none or the
    ///   player isn't red or blue.
    /// - Throws: `EngineError` when the server can't list the entities at a point.
    mutating func teamSpawnPoint(for team: Int32, phase: PlayerTeamState.Phase) throws(EngineError) -> Int? {
        let colour: String
        switch team {
        case Team.red.rawValue: colour = "red"
        case Team.blue.rawValue: colour = "blue"
        default: return nil
        }
        let name = "team_CTF_\(colour)\(phase == .beginning ? "player" : "spawn")"
        var spots: [Int] = []
        var current: Int?
        while let spot = find(name, after: current, in: \.classname) {
            current = spot
            if try wouldTelefrag(at: spot) { continue }
            spots.append(spot)
            if spots.count == Self.teamSpawnPointLimit { break }
        }
        guard !spots.isEmpty else { return find(name, after: nil, in: \.classname) }
        return spots[Int(random.next() % Int32(spots.count))]
    }

    /// Once a second, notes where each team player is and sends every team player its team's overlay
    /// (`CheckTeamStatus`, `g_team.c`).
    ///
    /// - Throws: `EngineError` when the server can't test visibility or stops the module.
    mutating func checkTeamStatus() throws(EngineError) {
        guard level.time &- level.lastTeamLocationTime > Self.teamLocationInterval else { return }
        level.lastTeamLocationTime = level.time
        let teams = [Team.red.rawValue, Team.blue.rawValue]
        for number in 0..<max(level.maximumClients, 0)
        where clients[number].persistent.connection == .connected && entities[number].isInUse
            && teams.contains(clients[number].session.team)
        {
            let location = try location(of: number)
            clients[number].persistent.teamState.location = location.map { entities[$0].health } ?? 0
        }
        for number in 0..<max(level.maximumClients, 0)
        where clients[number].persistent.connection == .connected && entities[number].isInUse
            && teams.contains(clients[number].session.team)
        {
            try sendTeamOverlay(to: number)
        }
    }

    /// Sends a player the overlay of its team: each team-mate's client, location, health, armour, weapon and
    /// powerups (`TeamplayInfoMessage`, `g_team.c`).
    ///
    /// - Parameter number: The player's entity.
    /// - Throws: `EngineError` when the server stops the module.
    mutating func sendTeamOverlay(to number: Int) throws(EngineError) {
        guard let client = entities[number].client, clients[client].persistent.wantsTeamInformation else { return }
        let team = clients[client].session.team
        var text = ""
        var count: Int32 = 0
        for other in 0..<max(level.maximumClients, 0) where count < Self.overlayLimit {
            guard entities[other].isInUse, let mate = entities[other].client, clients[mate].session.team == team
            else { continue }
            let player = clients[mate].playerState
            let entry = QVMFormat.format(
                " %i %i %i %i %i %i", .integer(Int32(other)), .integer(clients[mate].persistent.teamState.location),
                .integer(max(player[.health], 0)), .integer(max(player[.armour], 0)), .integer(player.weapon),
                .integer(entities[other].state.powerups))
            if text.gameBytes.count + entry.gameBytes.count > 8192 { break }
            text += entry
            count += 1
        }
        let command = QVMFormat.format("tinfo %i %s", .integer(count), .string(text))
        try services.sendServerCommand(command, to: number, in: &self)
    }
}
