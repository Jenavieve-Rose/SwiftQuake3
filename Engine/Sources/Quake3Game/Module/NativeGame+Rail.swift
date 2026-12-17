// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The length of a server frame in milliseconds, by which the game times thinks (`FRAMETIME`, `g_local.h`).
    static let frameTime: Int32 = 100

    /// Fires the railgun through up to four entities, draws its trail, and gives "impressive" for two hits in a
    /// row (`weapon_railgun_fire`, `g_weapon.c`).
    ///
    /// The rail stops at anything solid; each entity it passes is unlinked so the next trace goes through it,
    /// then all are linked again.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - aim: The shot.
    /// - Throws: `EngineError` when a trace fails or there is no free entity for the trail.
    mutating func fireRail(_ number: Int, aim: WeaponAim) throws(EngineError) {
        let end = aim.muzzle + aim.forward * 8192
        // `G_Damage` normalises the shared `forward` in place, so each hit after the first is pushed along the
        // vector the one before left behind.
        var forward = aim.forward
        var unlinked: [Int] = []
        var hits: Int32 = 0
        var trace: GameTrace
        repeat {
            trace = try shotTrace(from: aim.muzzle, to: end, passing: number)
            if trace.entityNumber >= Int32(Self.lastNormalEntity) { break }
            let hit = Int(trace.entityNumber)
            if entities[hit].takesDamage {
                if isAccuracyHit(on: hit, by: number) { hits += 1 }
                forward =
                    try damage(
                        hit, inflictor: number, attacker: number, direction: forward,
                        point: trace.result.endPosition, amount: aim.scaled(100), method: .railgun) ?? forward
            }
            if trace.result.contents.contains(.solid) { break }
            try services.unlink(handle(of: hit), in: &self)
            unlinked.append(hit)
        } while unlinked.count < Self.railHitLimit
        for hit in unlinked { try services.link(handle(of: hit), in: &self) }
        let point = snapped(trace.result.endPosition, towards: aim.muzzle)
        let trail = try spawnTemporaryEntity(at: point, event: .railTrail)
        entities[trail].state.clientNumber = entities[number].state.clientNumber
        entities[trail].state.origin2 = aim.muzzle + aim.right * 4 + aim.up * -1
        entities[trail].state.eventParameter =
            trace.result.surfaceFlags.contains(.noImpact) ? 255 : directionByte(trace.normal)
        guard let client = entities[number].client else { return }
        guard hits != 0 else {
            clients[client].accurateCount = 0
            return
        }
        clients[client].accurateCount &+= hits
        if clients[client].accurateCount >= 2 {
            clients[client].accurateCount &-= 2
            clients[client].playerState[.impressiveCount] &+= 1
            award(.impressiveAward, to: client)
        }
        clients[client].accuracyHits &+= 1
    }

    /// Catches the grappling hook on what it hit, or on the wall, and starts pulling its owner
    /// (the hook's part of `G_MissileImpact`, `g_missile.c`).
    ///
    /// A hook that catches a player follows that player's middle. id rounds that point towards the hook's
    /// start twice, which can move it a further unit; so does the port.
    ///
    /// - Parameters:
    ///   - number: The hook.
    ///   - other: The entity it hit.
    ///   - trace: The trace that hit.
    /// - Throws: `EngineError` when there is no free entity for the event.
    mutating func catchHook(_ number: Int, on other: Int, trace: GameTrace) throws(EngineError) {
        let event = try spawn()
        let start = entities[number].state.position.base
        var point: Vector3
        if entities[other].takesDamage && entities[other].client != nil {
            addEvent(EntityEvent.missileHit.rawValue, parameter: directionByte(trace.normal), to: event)
            entities[event].state.otherEntity = Int32(other)
            entities[number].enemy = other
            point = snapped(middle(of: other), towards: start)
        } else {
            point = trace.result.endPosition
            addEvent(EntityEvent.missileMiss.rawValue, parameter: directionByte(trace.normal), to: event)
            entities[number].enemy = nil
        }
        point = snapped(point, towards: start)
        entities[event].freeAfterEvent = true
        entities[event].state.entityType = EntityType.general.rawValue
        entities[number].state.entityType = EntityType.grapple.rawValue
        setOrigin(of: number, to: point)
        setOrigin(of: event, to: point)
        entities[number].think = .followHook
        entities[number].nextThink = level.time &+ Self.frameTime
        if let parent = entities[number].parent, let client = entities[parent].client {
            clients[client].playerState.movementFlags |= MovementFlags.grapplePull.rawValue
            clients[client].playerState.grapplePoint = entities[number].shared.origin
        }
        try services.link(handle(of: number), in: &self)
        try services.link(handle(of: event), in: &self)
    }

    /// Returns the middle of an entity's box in the world.
    ///
    /// - Parameter number: The entity.
    /// - Returns: Its origin plus the middle of its box, each axis as id adds it.
    private func middle(of number: Int) -> Vector3 {
        let shared = entities[number].shared
        return shared.origin + (shared.minimums + shared.maximums) * 0.5
    }

    /// Lets go of a grappling hook: its owner stops being pulled, and the hook is freed (`Weapon_HookFree`,
    /// `g_weapon.c`).
    ///
    /// - Parameter number: The hook.
    /// - Throws: `EngineError` as ``freeEntity(_:)`` does.
    mutating func freeHook(_ number: Int) throws(EngineError) {
        if let parent = entities[number].parent, let client = entities[parent].client {
            clients[client].hook = nil
            clients[client].playerState.movementFlags &= ~MovementFlags.grapplePull.rawValue
        }
        try freeEntity(number)
    }

    /// Moves a caught grappling hook to the middle of the player it caught, and tells its owner where it is
    /// (`Weapon_HookThink`, `g_weapon.c`).
    ///
    /// It sets no next think, so as in id it runs once after the catch.
    ///
    /// - Parameter number: The hook.
    mutating func followHook(_ number: Int) {
        if let enemy = entities[number].enemy {
            setOrigin(of: number, to: snapped(middle(of: enemy), towards: entities[number].shared.origin))
        }
        if let parent = entities[number].parent, let client = entities[parent].client {
            clients[client].playerState.grapplePoint = entities[number].shared.origin
        }
    }
}
