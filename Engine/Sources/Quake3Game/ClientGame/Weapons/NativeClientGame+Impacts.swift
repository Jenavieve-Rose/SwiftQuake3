// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws a shot hitting a wall: its sound, explosion, light and mark (`CG_MissileHitWall`, `cg_weapons.c`).
    ///
    /// id also passes the kind of surface for the sound, which 1.32b never uses.
    ///
    /// ```swift
    /// try missileHitWall(weapon: state.weapon, client: 0, origin: origin, direction: direction)
    /// ```
    ///
    /// - Parameters:
    ///   - weapon: The weapon's number; numbers no weapon has draw as the lightning gun.
    ///   - client: The shooter, whose colours colour a railgun's flash and mark.
    ///   - origin: Where the shot hit.
    ///   - direction: The surface's normal.
    /// - Throws: `EngineError` when an effect can't be made.
    mutating func missileHitWall(weapon: Int32, client: Int32, origin: Vector3, direction: Vector3) throws(EngineError)
    {
        let media = level.media
        var impact = WallImpact()
        switch Weapon(rawValue: weapon) {
        case .grenadeLauncher:
            impact = WallImpact(
                model: media.models.dishFlashModel, shader: media.shaders.grenadeExplosionShader,
                sound: media.sounds.rocketExplosionSound, mark: media.shaders.burnMarkShader, radius: 64, light: 300,
                isSprite: true)
        case .rocketLauncher:
            impact = WallImpact(
                model: media.models.dishFlashModel, shader: media.shaders.rocketExplosionShader,
                sound: media.sounds.rocketExplosionSound, mark: media.shaders.burnMarkShader, radius: 64, light: 300,
                isSprite: true)
            impact.duration = 1000
            impact.lightColour = Vector3(1, 0.75, 0)
            if variable(.oldRocket).integer == 0 {
                try particleExplosion(
                    "explode1", origin: ClientMath.multiplyAdd(origin, 24, direction), velocity: direction * 64,
                    duration: 1400, startSize: 20, endSize: 30)
            }
        case .railgun, .plasmaGun:
            impact = WallImpact(
                model: media.models.ringFlashModel,
                shader: weapon == Weapon.railgun.rawValue
                    ? media.shaders.railExplosionShader : media.shaders.plasmaExplosionShader,
                sound: media.sounds.plasmaExplosionSound, mark: media.shaders.energyMarkShader,
                radius: weapon == Weapon.railgun.rawValue ? 24 : 16)
        case .bfg:
            impact = WallImpact(
                model: media.models.dishFlashModel, shader: media.shaders.bfgExplosionShader,
                sound: media.sounds.rocketExplosionSound, mark: media.shaders.burnMarkShader, radius: 32,
                isSprite: true)
        case .shotgun:
            impact = WallImpact(
                model: media.models.bulletFlashModel, shader: media.shaders.bulletExplosionShader, sound: 0,
                mark: media.shaders.bulletMarkShader, radius: 4)
        case .machineGun:
            let roll = random.next() & 3
            let sound =
                roll == 0
                ? media.sounds.ricochet1Sound : roll == 1 ? media.sounds.ricochet2Sound : media.sounds.ricochet3Sound
            impact = WallImpact(
                model: media.models.bulletFlashModel, shader: media.shaders.bulletExplosionShader, sound: sound,
                mark: media.shaders.bulletMarkShader, radius: 8)
        default:
            let roll = random.next() & 3
            let sound =
                roll < 2
                ? media.sounds.lightningHit2Sound
                : roll == 2 ? media.sounds.lightningHit1Sound : media.sounds.lightningHit3Sound
            impact = WallImpact(sound: sound, mark: media.shaders.holeMarkShader, radius: 12)
        }
        try drawWallImpact(impact, weapon: weapon, client: client, origin: origin, direction: direction)
    }

    /// Plays and draws a wall impact once its weapon's effects are chosen, the end of `CG_MissileHitWall`.
    ///
    /// - Parameters:
    ///   - impact: The effects.
    ///   - weapon: The weapon's number.
    ///   - client: The shooter.
    ///   - origin: Where the shot hit.
    ///   - direction: The surface's normal.
    /// - Throws: `EngineError` when an effect can't be made.
    private mutating func drawWallImpact(
        _ impact: WallImpact, weapon: Int32, client: Int32, origin: Vector3, direction: Vector3
    ) throws(EngineError) {
        if impact.sound != 0 {
            services.startSound(
                impact.sound, at: origin, entity: GameRules.worldEntity, channel: SoundChannel.automatic.rawValue)
        }
        let information = level.clients[Int(client) & (Self.clientCount - 1)]
        if impact.model != 0 {
            let index = try makeExplosion(
                at: origin, direction: direction, model: impact.model, shader: impact.shader,
                duration: impact.duration, isSprite: impact.isSprite)
            localEntities[index].light = impact.light
            localEntities[index].lightColour = impact.lightColour
            if weapon == Weapon.railgun.rawValue {
                let colour = information.colour1
                localEntities[index].colour.x = colour.x
                localEntities[index].colour.y = colour.y
                localEntities[index].colour.z = colour.z
            }
        }
        let isAlphaFade = impact.mark == level.media.shaders.energyMarkShader
        let colour = weapon == Weapon.railgun.rawValue ? SIMD4(information.colour2, 1) : SIMD4<Float>(1, 1, 1, 1)
        try impactMark(
            shader: impact.mark, origin: origin, direction: direction, orientation: random.fraction() * 360,
            colour: colour, isAlphaFade: isAlphaFade, radius: impact.radius, isTemporary: false)
    }

    /// Draws a shot hitting a player: blood, and an explosion for a rocket or grenade
    /// (`CG_MissileHitPlayer`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - weapon: The weapon's number.
    ///   - origin: Where the shot hit.
    ///   - direction: The direction back along the shot.
    ///   - entity: The player hit.
    /// - Throws: `EngineError` when an effect can't be made.
    mutating func missileHitPlayer(
        weapon: Int32, origin: Vector3, direction: Vector3, entity: Int32
    ) throws(EngineError) {
        bleed(at: origin, entity: entity)
        if weapon == Weapon.grenadeLauncher.rawValue || weapon == Weapon.rocketLauncher.rawValue {
            try missileHitWall(weapon: weapon, client: 0, origin: origin, direction: direction)
        }
    }

    /// Draws a tracer: a streak along part of a bullet's path, with its sound (`CG_Tracer`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - source: The muzzle.
    ///   - destination: Where the bullet hit.
    mutating func tracer(from source: Vector3, to destination: Vector3) {
        var forward = destination - source
        let length = forward.normalize()
        if length < 100 { return }
        let begin = 50 + random.fraction() * (length - 60)
        let end = min(begin + variable(.tracerLength).value, length)
        let start = ClientMath.multiplyAdd(source, begin, forward)
        let finish = ClientMath.multiplyAdd(source, end, forward)
        let viewAxis = view.renderView.axis
        let along = forward.dot(viewAxis.left)
        let across = forward.dot(viewAxis.up)
        var right = viewAxis.left * across
        right = ClientMath.multiplyAdd(right, -along, viewAxis.up)
        right.normalize()
        let width = variable(.tracerWidth).value
        let white = SIMD4<UInt8>(repeating: 255)
        let vertices = [
            PolygonVertex(
                position: ClientMath.multiplyAdd(finish, width, right), textureCoordinates: SIMD2(0, 1), colour: white),
            PolygonVertex(
                position: ClientMath.multiplyAdd(finish, -width, right), textureCoordinates: SIMD2(1, 0), colour: white),
            PolygonVertex(
                position: ClientMath.multiplyAdd(start, -width, right), textureCoordinates: SIMD2(1, 1), colour: white),
            PolygonVertex(
                position: ClientMath.multiplyAdd(start, width, right), textureCoordinates: SIMD2(0, 0), colour: white),
        ]
        services.addPolygons(shader: level.media.shaders.tracerShader, vertexCount: 4, vertices: vertices, count: 1)
        let midpoint = (start + finish) * 0.5
        services.startSound(
            level.media.sounds.tracerSound, at: midpoint, entity: GameRules.worldEntity,
            channel: SoundChannel.automatic.rawValue)
    }

    /// Returns where a player's shots start, or `nil` when the entity isn't in the snapshot
    /// (`CG_CalcMuzzlePoint`, `cg_weapons.c`).
    ///
    /// - Parameter number: The shooter's entity number.
    /// - Returns: The muzzle.
    private func muzzlePoint(of number: Int32) -> Vector3? {
        if let player = view.snapshot?.player, number == player.clientNumber {
            var muzzle = player.origin
            muzzle.z += Float(player.viewHeight)
            return ClientMath.multiplyAdd(muzzle, 14, GameMath.directions(of: player.viewAngles).forward)
        }
        let entity = entities[Int(number) & (Self.entityCount - 1)]
        if !entity.isCurrentValid { return nil }
        var muzzle = entity.currentState.position.base
        let forward = GameMath.directions(of: entity.currentState.rotation.base).forward
        let animation = entity.currentState.legsAnimation & ~Animation.toggleBit
        let isCrouched =
            animation == Animation.legsWalkCrouched.rawValue || animation == Animation.legsIdleCrouched.rawValue
        muzzle.z += Float(isCrouched ? GameRules.crouchingViewHeight : GameRules.standingViewHeight)
        return ClientMath.multiplyAdd(muzzle, 14, forward)
    }

    /// Draws a bullet: its bubbles and tracer from the shooter, then blood or a wall impact
    /// (`CG_Bullet`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - end: Where the bullet hit.
    ///   - source: The shooter's entity number, or a negative number for none.
    ///   - normal: The surface's normal.
    ///   - isFlesh: A Boolean value that indicates whether it hit a player.
    ///   - fleshEntity: The player hit.
    /// - Throws: `EngineError` when a trace fails or an effect can't be made.
    mutating func bullet(
        end: Vector3, source: Int32, normal: Vector3, isFlesh: Bool, fleshEntity: Int32
    ) throws(EngineError) {
        if source >= 0, variable(.tracerChance).value > 0, let start = muzzlePoint(of: source) {
            let sourceContents = try services.pointContents(start, model: 0)
            let destinationContents = try services.pointContents(end, model: 0)
            if sourceContents == destinationContents, sourceContents.contains(.water) {
                bubbleTrail(from: start, to: end, spacing: 32)
            } else if sourceContents.contains(.water) {
                let surface = try services.trace(
                    from: end, to: start, box: Bounds(minimum: .zero, maximum: .zero), model: 0, mask: .water,
                    placement: nil)
                bubbleTrail(from: start, to: surface.endPosition, spacing: 32)
            } else if destinationContents.contains(.water) {
                let surface = try services.trace(
                    from: start, to: end, box: Bounds(minimum: .zero, maximum: .zero), model: 0, mask: .water,
                    placement: nil)
                bubbleTrail(from: surface.endPosition, to: end, spacing: 32)
            }
            if random.fraction() < variable(.tracerChance).value { tracer(from: start, to: end) }
        }
        if isFlesh {
            bleed(at: end, entity: fleshEntity)
        } else {
            try missileHitWall(weapon: Weapon.machineGun.rawValue, client: 0, origin: end, direction: normal)
        }
    }
}
