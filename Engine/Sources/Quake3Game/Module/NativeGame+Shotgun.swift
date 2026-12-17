// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Fires the shotgun: an event that the clients draw the pattern from, and eleven pellets from the same seed
    /// (`weapon_supershotgun_fire` and `ShotgunPattern`, `g_weapon.c`).
    ///
    /// The pattern spreads around the event's direction, cut to whole units, but each pellet pushes along the
    /// player's aim, as id's do. One hit or more counts once for accuracy.
    ///
    /// - Parameters:
    ///   - number: The player's entity.
    ///   - aim: The shot.
    /// - Throws: `EngineError` when a trace fails or there's no free entity for the event.
    mutating func fireShotgun(_ number: Int, aim: WeaponAim) throws(EngineError) {
        let event = try spawnTemporaryEntity(at: aim.muzzle, event: .shotgun)
        let direction = GameMath.truncated(aim.forward * 4096)
        entities[event].state.origin2 = direction
        let seed = random.next() & 255
        entities[event].state.eventParameter = seed
        entities[event].state.otherEntity = Int32(number)
        let origin = entities[event].state.position.base
        let forward = direction.normalized
        let right = forward.perpendicular
        let up = forward.cross(right)
        var pattern = QuakeRandom(seed: seed)
        // Each pellet's `G_Damage` normalises the shared `forward` in place, and the next pellet is pushed along
        // what it left behind.
        var push = aim.forward
        var hitClient = false
        for _ in 0..<Self.shotgunPelletCount {
            let across = pattern.nextSigned() * Self.shotgunSpread * 16
            let upwards = pattern.nextSigned() * Self.shotgunSpread * 16
            let end = origin + forward * (8192 * 16) + right * across + up * upwards
            if try firePellet(from: origin, to: end, by: number, aim: aim, push: &push) && !hitClient {
                hitClient = true
                if let client = entities[number].client { clients[client].accuracyHits &+= 1 }
            }
        }
    }

    /// Returns `true` if a shotgun pellet hits a player that counts for accuracy; otherwise, `false`, and hurts
    /// what it hits (`ShotgunPellet`, `g_weapon.c`).
    ///
    /// - Parameters:
    ///   - start: Where the pellet starts.
    ///   - end: Where it would stop.
    ///   - number: The player's entity.
    ///   - aim: The shot, whose quad factor scales the damage.
    ///   - push: The direction the pellet pushes what it hurts: the shot's `forward` as the pellets before have
    ///     left it, updated to what `G_Damage` leaves behind.
    /// - Returns: Whether it hit a player.
    /// - Throws: `EngineError` when a trace fails or the damage does.
    private mutating func firePellet(
        from start: Vector3, to end: Vector3, by number: Int, aim: WeaponAim, push: inout Vector3
    ) throws(EngineError) -> Bool {
        let trace = try shotTrace(from: start, to: end, passing: number)
        let hit = Int(trace.entityNumber)
        guard !trace.result.surfaceFlags.contains(.noImpact), entities[hit].takesDamage else { return false }
        push =
            try damage(
                hit, inflictor: number, attacker: number, direction: push, point: trace.result.endPosition,
                amount: aim.scaled(Self.shotgunDamage), method: .shotgun) ?? push
        return isAccuracyHit(on: hit, by: number)
    }
}
