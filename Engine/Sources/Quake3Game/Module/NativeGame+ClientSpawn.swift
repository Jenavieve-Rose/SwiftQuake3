// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Places a client fresh in the world, after its first begin and after each respawn, resetting everything
    /// but its persistent data (`ClientSpawn`, `g_client.c`).
    ///
    /// A spectator starts at the intermission view. A player starts at a spawn point far from where it was, or
    /// at the initial point the first time a local player spawns, with a machine gun, a gauntlet, and 25 health
    /// over its maximum, which counts down. One movement frame drops it to the floor.
    ///
    /// ```swift
    /// try game.spawnClient(0)
    /// ```
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the map has no spawn point or the server stops the module.
    mutating func spawnClient(_ number: Int) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let spawn = try chooseSpawnPoint(for: number)
        try resetClient(client, entity: number)
        makePlayerBody(number)
        clients[client].playerState.clientNumber = Int32(number)
        equip(client)
        entities[number].health = clients[client].playerState[.health]
        setOrigin(of: number, to: spawn.origin)
        clients[client].playerState.origin = spawn.origin
        clients[client].playerState.movementFlags |= MovementFlags.respawned.rawValue
        clients[client].persistent.command = try services.userCommand(of: client)
        setViewAngles(of: number, to: spawn.angles)
        if clients[client].session.team != Team.spectator.rawValue {
            try killBox(of: number)
            try services.link(handle(of: number), in: &self)
            clients[client].playerState.weapon = Weapon.machineGun.rawValue
            clients[client].playerState.weaponState = WeaponState.ready.rawValue
        }
        clients[client].playerState.movementFlags |= MovementFlags.knockback.rawValue
        clients[client].playerState.movementTime = 100
        clients[client].respawnTime = level.time
        clients[client].inactivityTime = level.time &+ variable(.inactivity).integer &* 1000
        clients[client].latchedButtons = 0
        clients[client].playerState.torsoAnimation = Animation.torsoStand.rawValue
        clients[client].playerState.legsAnimation = Animation.legsIdle.rawValue
        try finishSpawning(number, at: spawn.point)
    }

    /// Clears a client's state for a new life, keeping its persistent data, its session, its ping, its accuracy
    /// and the flags that outlive a death (the reset in `ClientSpawn`, `g_client.c`).
    ///
    /// The spawn count goes up by one, the air runs out 12 seconds on, and the handicap in the client's settings
    /// becomes its maximum health. The teleport flag flips, so that the client's view snaps to the new place.
    ///
    /// - Parameters:
    ///   - client: The client.
    ///   - number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func resetClient(_ client: Int, entity number: Int) throws(EngineError) {
        clients[client].persistent.teamState.phase = .active
        entities[number].state.entityFlags &= ~EntityFlags.kamikaze.rawValue
        let kept: EntityFlags = [.teleported, .voted, .teamVoted]
        let flags = clients[client].playerState.effects.intersection(kept).symmetricDifference(.teleported)
        var fresh = GameClient()
        let old = clients[client]
        fresh.persistent = old.persistent
        fresh.session = old.session
        fresh.playerState.ping = old.playerState.ping
        fresh.accuracyHits = old.accuracyHits
        fresh.accuracyShots = old.accuracyShots
        fresh.lastKilledClient = -1
        fresh.playerState.persistent = old.playerState.persistent
        fresh.playerState.eventSequence = old.playerState.eventSequence
        clients[client] = fresh
        clients[client].playerState[.spawnCount] &+= 1
        clients[client].playerState[.team] = clients[client].session.team
        clients[client].airOutTime = level.time &+ 12000
        let handicap = QVMLibrary.integer(from: Self.value(of: "handicap", in: try services.userInfo(of: number)))
        clients[client].persistent.maximumHealth = (1...100).contains(handicap) ? handicap : 100
        clients[client].playerState[.maximumHealth] = clients[client].persistent.maximumHealth
        clients[client].playerState.effects = flags
    }

    /// Makes a client's entity a player's body: solid, able to be hurt, the player's box, and not in the water.
    ///
    /// - Parameter number: The client's entity.
    private mutating func makePlayerBody(_ number: Int) {
        entities[number].state.groundEntity = GameRules.noEntity
        entities[number].takesDamage = true
        entities[number].isInUse = true
        entities[number].classname = "player"
        entities[number].shared.contents = Int32(bitPattern: ContentFlags.body.rawValue)
        entities[number].clipMask = Int32(bitPattern: ContentFlags.playerSolid.rawValue)
        entities[number].die = .player
        entities[number].waterLevel = 0
        entities[number].waterType = 0
        entities[number].flags = 0
        entities[number].shared.minimums = Self.playerBox.minimum
        entities[number].shared.maximums = Self.playerBox.maximum
    }

    /// Ends a spawn: the intermission view or the spawn point's targets and the best weapon held, then one frame
    /// of thinking that drops the player to the floor (the end of `ClientSpawn`, `g_client.c`).
    ///
    /// - Parameters:
    ///   - number: The client's entity.
    ///   - point: The spawn point, whose targets fire; `nil` for a spectator.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func finishSpawning(_ number: Int, at point: Int?) throws(EngineError) {
        guard let client = entities[number].client else { return }
        if level.intermissionTime != 0 {
            moveToIntermission(number)
        } else {
            try useTargets(of: point, activator: number)
            let weapons = clients[client].playerState[.weapons]
            clients[client].playerState.weapon =
                (1..<Weapon.count).reversed().first { weapons & (1 << $0) != 0 } ?? 1
        }
        clients[client].playerState.commandTime = level.time &- 100
        clients[client].persistent.command.serverTime = level.time
        try thinkClient(number)
        if clients[client].session.team != Team.spectator.rawValue {
            clients[client].playerState.write(into: &entities[number].state, snapping: true)
            entities[number].shared.origin = clients[client].playerState.origin
            try services.link(handle(of: number), in: &self)
        }
        try endClientFrame(number)
        clients[client].playerState.write(into: &entities[number].state, snapping: true)
    }

    /// Returns where a client spawns: the intermission view for a spectator, otherwise a spawn point that suits
    /// it (the choice at the start of `ClientSpawn`, `g_client.c`).
    ///
    /// Bots skip points marked `nobots`, and people those marked `nohumans`, choosing again until one suits. In
    /// capture the flag a player spawns at its team's points instead (`SelectCTFSpawnPoint`, `g_team.c`), or,
    /// when the map has none, at the deathmatch point furthest from the world's origin.
    ///
    /// - Parameter number: The client's entity.
    /// - Returns: The spawn point, or `nil` for a spectator, and the origin and angles to start with.
    /// - Throws: `EngineError` as ``furthestSpawnPoint(from:)`` does.
    private mutating func chooseSpawnPoint(
        for number: Int
    ) throws(EngineError) -> (point: Int?, origin: Vector3, angles: Vector3) {
        guard let client = entities[number].client else { return (nil, .zero, .zero) }
        if clients[client].session.team == Team.spectator.rawValue {
            try findIntermissionPoint()
            return (nil, level.intermissionOrigin, level.intermissionAngles)
        }
        if variable(.gameType).integer >= GameType.captureTheFlag.rawValue {
            let phase = clients[client].persistent.teamState.phase
            guard let spot = try teamSpawnPoint(for: clients[client].session.team, phase: phase) else {
                return try furthestSpawnPoint(from: .zero)
            }
            return place(at: spot)
        }
        let isBot = entities[number].shared.serverFlags.contains(.bot)
        while true {
            let spawn: (point: Int, origin: Vector3, angles: Vector3)
            if !clients[client].persistent.isInitialSpawn && clients[client].persistent.isLocal {
                clients[client].persistent.isInitialSpawn = true
                spawn = try initialSpawnPoint()
            } else {
                spawn = try furthestSpawnPoint(from: clients[client].playerState.origin)
            }
            let flags = entities[spawn.point].flags
            if flags & Self.noBotsFlag != 0 && isBot { continue }
            if flags & Self.noHumansFlag != 0 && !isBot { continue }
            return spawn
        }
    }

    /// Gives a fresh player its starting weapons and health (part of `ClientSpawn`, `g_client.c`).
    ///
    /// The machine gun has 50 rounds in a team game and 100 in any other; the gauntlet and the grappling hook
    /// need none.
    ///
    /// - Parameter client: The client's number.
    private mutating func equip(_ client: Int) {
        let machineGun = Weapon.machineGun.rawValue
        clients[client].playerState[.weapons] = 1 << machineGun | 1 << Weapon.gauntlet.rawValue
        clients[client].playerState.ammunition[Int(machineGun)] =
            variable(.gameType).integer == GameType.team.rawValue ? 50 : 100
        clients[client].playerState.ammunition[Int(Weapon.gauntlet.rawValue)] = -1
        clients[client].playerState.ammunition[Int(Weapon.grapplingHook.rawValue)] = -1
        clients[client].playerState[.health] = clients[client].playerState[.maximumHealth] &+ 25
    }
}
