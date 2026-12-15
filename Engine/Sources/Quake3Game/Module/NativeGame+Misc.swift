// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// How long a teleported player can't steer, in milliseconds (`TeleportPlayer`, `g_misc.c`).
    static let teleportHoldTime: Int32 = 160

    /// Moves a player to `origin`, facing `angles` and moving that way at 400 units a second, and kills whatever
    /// player stood there (`TeleportPlayer`, `g_misc.c`).
    ///
    /// A spectator goes without the effects and the kill, and isn't linked.
    ///
    /// ```swift
    /// try teleport(number, to: destination, facing: angles)
    /// ```
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - origin: Where it goes; it lands one unit above.
    ///   - angles: The way it faces, in degrees.
    /// - Throws: `EngineError` when there is no free entity for the effects, or as ``killBox(of:)`` does.
    mutating func teleport(_ number: Int, to origin: Vector3, facing angles: Vector3) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let isSpectator = clients[client].session.team == Team.spectator.rawValue
        if !isSpectator {
            let out = try spawnTemporaryEntity(at: clients[client].playerState.origin, event: .teleportOut)
            entities[out].state.clientNumber = entities[number].state.clientNumber
            let arrival = try spawnTemporaryEntity(at: origin, event: .teleportIn)
            entities[arrival].state.clientNumber = entities[number].state.clientNumber
        }
        try services.unlink(handle(of: number), in: &self)
        var player = clients[client].playerState
        player.origin = origin
        player.origin.z += 1
        player.velocity = GameMath.directions(of: angles).forward * 400
        player.movementTime = Self.teleportHoldTime
        player.movementFlags |= MovementFlags.knockback.rawValue
        player.entityFlags ^= EntityFlags.teleported.rawValue
        clients[client].playerState = player
        setViewAngles(of: number, to: angles)
        if !isSpectator { try killBox(of: number) }
        clients[client].playerState.write(into: &entities[number].state, snapping: true)
        entities[number].shared.origin = clients[client].playerState.origin
        if !isSpectator { try services.link(handle(of: number), in: &self) }
    }

    /// Runs `setviewpos`, which teleports the player to `x y z` facing `yaw` (`Cmd_SetViewpos_f`, `g_cmds.c`).
    ///
    /// - Parameter number: The client's entity.
    /// - Throws: `EngineError` when the server stops the module or the teleport fails.
    mutating func runSetViewPosition(_ number: Int) throws(EngineError) {
        if variable(.cheats).integer == 0 {
            try services.sendServerCommand("print \"Cheats are not enabled on this server.\n\"", to: number, in: &self)
            return
        }
        if services.argumentCount != 5 {
            try services.sendServerCommand("print \"usage: setviewpos x y z yaw\n\"", to: number, in: &self)
            return
        }
        let origin = Vector3(
            QVMLibrary.float(from: services.argument(1)), QVMLibrary.float(from: services.argument(2)),
            QVMLibrary.float(from: services.argument(3)))
        try teleport(number, to: origin, facing: Vector3(0, QVMLibrary.float(from: services.argument(4)), 0))
    }

    /// Sets up a portal surface: a mirror when it has no target, otherwise a view from the camera it targets,
    /// found a frame later (`SP_misc_portal_surface`, `g_misc.c`).
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when it can't be linked.
    mutating func spawnPortalSurface(_ number: Int) throws(EngineError) {
        entities[number].shared.minimums = .zero
        entities[number].shared.maximums = .zero
        try services.link(handle(of: number), in: &self)
        entities[number].shared.serverFlags = .portal
        entities[number].state.entityType = EntityType.portal.rawValue
        if entities[number].target == nil {
            entities[number].state.origin2 = entities[number].state.origin
        } else {
            entities[number].think = .locateCamera
            entities[number].nextThink = level.time &+ 100
        }
    }

    /// Points a portal surface at its camera: where the camera is, how it turns, and the way it looks
    /// (`locateCamera`, `g_misc.c`).
    ///
    /// The camera's first spawn flag turns it slowly, its second fast, and its third stops it swinging. It looks
    /// at its own target, or along its angles.
    ///
    /// - Parameter number: The portal surface.
    /// - Throws: `EngineError` when the surface has to be freed.
    mutating func locateCamera(_ number: Int) throws(EngineError) {
        guard let owner = pickTarget(named: entities[number].target) else {
            print("Couldn't find target for misc_partal_surface\n")
            return try freeEntity(number)
        }
        entities[number].shared.owner = Int32(owner)
        let flags = entities[owner].spawnFlags
        if flags & 1 != 0 {
            entities[number].state.frame = 25
        } else if flags & 2 != 0 {
            entities[number].state.frame = 75
        }
        entities[number].state.powerups = flags & 4 != 0 ? 0 : 1
        entities[number].state.clientNumber = entities[owner].state.clientNumber
        entities[number].state.origin2 = entities[owner].state.origin
        var direction: Vector3
        if let target = pickTarget(named: entities[owner].target) {
            direction = entities[target].state.origin - entities[owner].state.origin
            direction.normalize()
        } else {
            // id's `G_SetMovedir` clears the camera's own angles.
            direction = Self.moveDirection(clearing: &entities[owner].state.angles)
        }
        entities[number].state.eventParameter = directionByte(direction)
    }

    /// Sets up a portal camera, whose `roll` turns the view about the way it looks (`SP_misc_portal_camera`,
    /// `g_misc.c`).
    ///
    /// The roll goes in the client number as a 256th of a turn.
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when it can't be linked.
    mutating func spawnPortalCamera(_ number: Int) throws(EngineError) {
        entities[number].shared.minimums = .zero
        entities[number].shared.maximums = .zero
        try services.link(handle(of: number), in: &self)
        let roll = spawnFloat("roll", default: "0")
        entities[number].state.clientNumber = Int32(truncating: roll / 360 * 256)
    }

    /// Sets up a shooter, which fires the missile of `weapon` each time it is used (`InitShooter`, `g_misc.c`).
    ///
    /// Its `random` is how many degrees a shot may stray, 1 by default, kept as the sine of that angle. A shooter
    /// with a target aims at it, found half a second later.
    ///
    /// - Parameters:
    ///   - number: The entity.
    ///   - weapon: The grenade launcher, the rocket launcher or the plasma gun.
    /// - Throws: `EngineError` when it can't be linked.
    mutating func spawnShooter(_ number: Int, weapon: Weapon) throws(EngineError) {
        entities[number].use = .shooter
        entities[number].state.weapon = weapon.rawValue
        if let index = GameItem.index(arming: weapon) { registeredItems[index] = true }
        entities[number].moveDirection = Self.moveDirection(clearing: &entities[number].state.angles)
        if entities[number].random == 0 { entities[number].random = 1 }
        entities[number].random = GameMath.sine(GameMath.pi * entities[number].random / 180)
        if entities[number].target != nil {
            entities[number].think = .finishShooter
            entities[number].nextThink = level.time &+ 500
        }
        try services.link(handle(of: number), in: &self)
    }

    /// Finds what a shooter aims at (`InitShooter_Finish`, `g_misc.c`).
    ///
    /// - Parameter number: The shooter.
    mutating func finishShooter(_ number: Int) {
        entities[number].enemy = pickTarget(named: entities[number].target)
        entities[number].think = nil
        entities[number].nextThink = 0
    }

    /// Fires a shooter's missile at its target, or along its direction, strayed at random (`Use_Shooter`,
    /// `g_misc.c`).
    ///
    /// - Parameter number: The shooter.
    /// - Throws: `EngineError` when there is no free entity for the missile.
    mutating func useShooter(_ number: Int) throws(EngineError) {
        var direction: Vector3
        if let enemy = entities[number].enemy {
            direction = entities[enemy].shared.origin - entities[number].state.origin
            direction.normalize()
        } else {
            direction = entities[number].moveDirection
        }
        let up = direction.perpendicular
        let right = up.cross(direction)
        direction += up * (random.signedFraction() * entities[number].random)
        direction += right * (random.signedFraction() * entities[number].random)
        direction.normalize()
        let kind: MissileKind? =
            switch Weapon(rawValue: entities[number].state.weapon) {
            case .grenadeLauncher: .grenade
            case .rocketLauncher: .rocket
            case .plasmaGun: .plasma
            default: nil
            }
        if let kind {
            let aim = WeaponAim(
                forward: direction, right: right, up: up, muzzle: entities[number].state.origin, quadFactor: 1)
            try fireMissile(kind, from: number, aim: aim)
        }
        addEvent(EntityEvent.fireWeapon.rawValue, parameter: 0, to: number)
    }
}
