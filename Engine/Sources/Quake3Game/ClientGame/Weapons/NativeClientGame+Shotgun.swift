// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the bubbles of a shotgun pellet's path through water, as `CG_ShotgunPellet` does.
    ///
    /// The contents are read at the muzzle and where the pellet stopped, but the water's surface is found
    /// along the whole line to `end`, as in id.
    ///
    /// - Parameters:
    ///   - start: The muzzle.
    ///   - stop: Where the pellet stopped.
    ///   - end: Where it would have stopped had nothing been in the way.
    /// - Throws: `EngineError` when no map is loaded.
    private mutating func pelletWaterTrail(from start: Vector3, stop: Vector3, end: Vector3) throws(EngineError) {
        let source = try services.pointContents(start, model: 0)
        let destination = try services.pointContents(stop, model: 0)
        if source == destination {
            if source.contains(.water) { bubbleTrail(from: start, to: stop, spacing: 32) }
        } else if source.contains(.water) {
            let surface = try services.trace(
                from: end, to: start, box: Bounds(minimum: .zero, maximum: .zero), model: 0, mask: .water,
                placement: nil)
            bubbleTrail(from: start, to: surface.endPosition, spacing: 32)
        } else if destination.contains(.water) {
            let surface = try services.trace(
                from: start, to: end, box: Bounds(minimum: .zero, maximum: .zero), model: 0, mask: .water,
                placement: nil)
            bubbleTrail(from: stop, to: surface.endPosition, spacing: 32)
        }
    }

    /// Draws one shotgun pellet: its bubbles and what it hits (`CG_ShotgunPellet`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - start: The muzzle.
    ///   - end: Where the pellet would stop.
    ///   - skipping: The shooter, whom it passes through.
    /// - Throws: `EngineError` when a trace fails or an effect can't be made.
    private mutating func shotgunPellet(from start: Vector3, to end: Vector3, skipping: Int32) throws(EngineError) {
        let trace = try gameTrace(
            from: start, to: end, box: Bounds(minimum: .zero, maximum: .zero), skipping: skipping,
            mask: ContentFlags.shot)
        let result = trace.result
        try pelletWaterTrail(from: start, stop: result.endPosition, end: end)
        if result.surfaceFlags.contains(.noImpact) { return }
        let normal = result.plane?.normal ?? .zero
        let hit = Int(trace.entityNumber) & (Self.entityCount - 1)
        if entities[hit].currentState.entityType == EntityType.player.rawValue {
            try missileHitPlayer(
                weapon: Weapon.shotgun.rawValue, origin: result.endPosition, direction: normal,
                entity: trace.entityNumber)
        } else {
            try missileHitWall(
                weapon: Weapon.shotgun.rawValue, client: 0, origin: result.endPosition, direction: normal)
        }
    }

    /// Draws a shotgun blast: a puff of smoke at the muzzle and the eleven pellets of the server's pattern
    /// (`CG_ShotgunFire` and `CG_ShotgunPattern`, `cg_weapons.c`).
    ///
    /// The event's parameter is the pattern's seed, so the pellets land where the server's did.
    ///
    /// - Parameter state: The shotgun event's entity state.
    /// - Throws: `EngineError` when a trace fails or an effect can't be made.
    mutating func shotgunFire(_ state: EntityState) throws(EngineError) {
        var towards = state.origin2 - state.position.base
        towards.normalize()
        let puffOrigin = state.position.base + towards * 32
        if !(try services.pointContents(state.position.base, model: 0)).contains(.water) {
            _ = smokePuff(
                at: puffOrigin, velocity: Vector3(0, 0, 8), radius: 32, colour: SIMD4(1, 1, 1, 0.33), duration: 900,
                startTime: view.time, fadeInTime: 0, flags: .keepsSize,
                shader: level.media.shaders.shotgunSmokePuffShader)
        }
        let origin = state.position.base
        let forward = state.origin2.normalized
        let right = ClientMath.perpendicular(to: forward)
        let up = forward.cross(right)
        var pattern = QuakeRandom(seed: state.eventParameter)
        for _ in 0..<NativeGame.shotgunPelletCount {
            let across = pattern.nextSigned() * NativeGame.shotgunSpread * 16
            let upwards = pattern.nextSigned() * NativeGame.shotgunSpread * 16
            var end = ClientMath.multiplyAdd(origin, 8192 * 16, forward)
            end = ClientMath.multiplyAdd(end, across, right)
            end = ClientMath.multiplyAdd(end, upwards, up)
            try shotgunPellet(from: origin, to: end, skipping: state.otherEntity)
        }
    }
}
