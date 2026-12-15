// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Makes rising bubbles along a line under water (`CG_BubbleTrail`, `cg_effects.c`).
    ///
    /// - Parameters:
    ///   - start: The line's start.
    ///   - end: The line's end.
    ///   - spacing: The distance between bubbles, in units.
    mutating func bubbleTrail(from start: Vector3, to end: Vector3, spacing: Float) {
        if variable(.noProjectileTrail).integer != 0 { return }
        var move = start
        var direction = end - start
        let length = direction.normalize()
        var step = random.next() % Int32(truncating: spacing)
        move = ClientMath.multiplyAdd(move, Float(step), direction)
        direction *= spacing
        while Float(step) < length {
            let index = localEntities.allocate()
            var entity = localEntities[index]
            entity.flags = .keepsSize
            entity.kind = .moveScaleFade
            entity.startTime = view.time
            entity.endTime = Int32(truncating: Float(view.time + 1000) + random.fraction() * 250)
            entity.lifeRate = 1 / Float(entity.endTime - entity.startTime)
            entity.renderEntity.shaderTime = Float(view.time) / 1000
            entity.renderEntity.type = RenderEntityKind.sprite.rawValue
            entity.renderEntity.rotation = 0
            entity.renderEntity.radius = 3
            entity.renderEntity.customShader = level.media.shaders.waterBubbleShader
            entity.renderEntity.shaderColour = SIMD4(repeating: 0xff)
            entity.colour.w = 1
            entity.position.motion = .linear
            entity.position.time = view.time
            entity.position.base = move
            entity.position.delta.x = random.signedFraction() * 5
            entity.position.delta.y = random.signedFraction() * 5
            entity.position.delta.z = random.signedFraction() * 5 + 6
            localEntities[index] = entity
            move += direction
            step = Int32(truncating: Float(step) + spacing)
        }
    }

    /// Makes a puff of smoke that drifts, grows and fades, and returns its slot (`CG_SmokePuff`, `cg_effects.c`).
    ///
    /// - Parameters:
    ///   - origin: Where it starts.
    ///   - velocity: How it drifts, in units a second.
    ///   - radius: Its size as it fades out.
    ///   - colour: Its red, green, blue and alpha, each from 0 to 1.
    ///   - duration: Its life in milliseconds.
    ///   - startTime: When it starts.
    ///   - fadeInTime: When it is fully shown, or a time not after `startTime` for one that starts shown.
    ///   - flags: Its options.
    ///   - shader: Its shader.
    /// - Returns: The puff's slot in ``localEntities``.
    @discardableResult
    mutating func smokePuff(
        at origin: Vector3, velocity: Vector3, radius: Float, colour: SIMD4<Float>, duration: Float,
        startTime: Int32, fadeInTime: Int32, flags: LocalEntityFlags, shader: Int32
    ) -> Int {
        let index = localEntities.allocate()
        var entity = localEntities[index]
        entity.flags = flags
        entity.radius = radius
        smokePuffSeed = 69069 &* smokePuffSeed &+ 1
        entity.renderEntity.rotation = Float(smokePuffSeed & 0xffff) / Float(0x10000) * 360
        entity.renderEntity.radius = radius
        entity.renderEntity.shaderTime = Float(startTime) / 1000
        entity.kind = .moveScaleFade
        entity.startTime = startTime
        entity.fadeInTime = fadeInTime
        entity.endTime = Int32(truncating: Float(startTime) + duration)
        if fadeInTime > startTime {
            entity.lifeRate = 1 / Float(entity.endTime - entity.fadeInTime)
        } else {
            entity.lifeRate = 1 / Float(entity.endTime - entity.startTime)
        }
        entity.colour = colour
        entity.position.motion = .linear
        entity.position.time = startTime
        entity.position.delta = velocity
        entity.position.base = origin
        entity.renderEntity.origin = origin
        entity.renderEntity.customShader = shader
        // The Rage Pro branch of id's code never runs: the renderer reports a generic card.
        entity.renderEntity.shaderColour = SIMD4(
            RenderEntity.colourByte(colour.x * 0xff), RenderEntity.colourByte(colour.y * 0xff),
            RenderEntity.colourByte(colour.z * 0xff), 0xff)
        entity.renderEntity.type = RenderEntityKind.sprite.rawValue
        entity.renderEntity.radius = entity.radius
        localEntities[index] = entity
        return index
    }

    /// Makes the flash where a player teleports in (`CG_SpawnEffect`, `cg_effects.c`).
    ///
    /// - Parameter origin: The player's origin.
    mutating func spawnEffect(at origin: Vector3) {
        let index = localEntities.allocate()
        var entity = localEntities[index]
        entity.kind = .fadeColour
        entity.startTime = view.time
        entity.endTime = view.time + 500
        entity.lifeRate = 1 / Float(entity.endTime - entity.startTime)
        entity.colour = SIMD4(repeating: 1)
        entity.renderEntity.type = RenderEntityKind.model.rawValue
        entity.renderEntity.shaderTime = Float(view.time) / 1000
        entity.renderEntity.customShader = level.media.shaders.teleportEffectShader
        entity.renderEntity.model = level.media.models.teleportEffectModel
        entity.renderEntity.axis = .identity
        entity.renderEntity.origin = origin
        entity.renderEntity.origin.z -= 24
        localEntities[index] = entity
    }

    /// Makes a score rise over the local player when `cg_scorePlum` is on (`CG_ScorePlum`, `cg_effects.c`).
    ///
    /// - Parameters:
    ///   - client: The player who scored; nothing happens for anyone but the local player.
    ///   - origin: Where it rises from.
    ///   - score: The score.
    mutating func scorePlum(client: Int32, origin: Vector3, score: Int32) {
        if client != view.predictedPlayerState.clientNumber || variable(.scorePlums).integer == 0 { return }
        let index = localEntities.allocate()
        var entity = localEntities[index]
        entity.kind = .scorePlum
        entity.startTime = view.time
        entity.endTime = view.time + 4000
        entity.lifeRate = 1 / Float(entity.endTime - entity.startTime)
        entity.colour = SIMD4(repeating: 1)
        entity.radius = Float(score)
        entity.position.base = origin
        if origin.z >= lastScorePlumOrigin.z - 20 && origin.z <= lastScorePlumOrigin.z + 20 {
            entity.position.base.z -= 20
        }
        lastScorePlumOrigin = origin
        entity.renderEntity.type = RenderEntityKind.sprite.rawValue
        entity.renderEntity.radius = 16
        entity.renderEntity.axis = ClientMath.axis(of: .zero)
        localEntities[index] = entity
    }

    /// Makes an explosion's model or sprite, and returns its slot (`CG_MakeExplosion`, `cg_effects.c`).
    ///
    /// The explosion starts up to 63 milliseconds in the past, so that several don't play in step.
    ///
    /// - Parameters:
    ///   - origin: Where it is.
    ///   - direction: The surface's normal; a sprite is moved 16 units along it, a model is turned to it.
    ///   - model: The model.
    ///   - shader: The shader.
    ///   - duration: Its life in milliseconds, above 0.
    ///   - isSprite: Whether it is a sprite rather than a model.
    /// - Returns: The explosion's slot in ``localEntities``.
    /// - Throws: `EngineError.drop(_:)` when `duration` is not above 0.
    @discardableResult
    mutating func makeExplosion(
        at origin: Vector3, direction: Vector3, model: Int32, shader: Int32, duration: Int32, isSprite: Bool
    ) throws(EngineError) -> Int {
        if duration <= 0 { throw error("CG_MakeExplosion: msec = %i", .integer(duration)) }
        let offset = random.next() & 63
        let index = localEntities.allocate()
        var entity = localEntities[index]
        let newOrigin: Vector3
        if isSprite {
            entity.kind = .spriteExplosion
            entity.renderEntity.rotation = Float(random.next() % 360)
            newOrigin = direction * 16 + origin
        } else {
            entity.kind = .explosion
            newOrigin = origin
            let angle = Float(random.next() % 360)
            entity.renderEntity.axis = Self.axis(turnedAround: direction, by: angle)
        }
        entity.startTime = view.time - offset
        entity.endTime = entity.startTime + duration
        entity.renderEntity.shaderTime = Float(entity.startTime) / 1000
        entity.renderEntity.model = model
        entity.renderEntity.customShader = shader
        entity.renderEntity.origin = newOrigin
        entity.renderEntity.oldOrigin = newOrigin
        entity.colour.x = 1
        entity.colour.y = 1
        entity.colour.z = 1
        localEntities[index] = entity
        return index
    }

    /// Returns an axis whose forward is `forward` and whose other two are turned about it by `degrees`
    /// (`RotateAroundDirection`, `q_math.c`).
    ///
    /// - Parameters:
    ///   - forward: The forward vector, a unit vector.
    ///   - degrees: The turn; 0 keeps the perpendicular `PerpendicularVector` picks.
    /// - Returns: The axis.
    static func axis(turnedAround forward: Vector3, by degrees: Float) -> Axis {
        var left = ClientMath.perpendicular(to: forward)
        if degrees != 0 { left = ClientMath.rotate(left, around: forward, degrees: degrees) }
        return Axis(forward: forward, left: left, up: forward.cross(left))
    }

    /// Makes a spray of blood where a player is hit, when `cg_blood` is on (`CG_Bleed`, `cg_effects.c`).
    ///
    /// - Parameters:
    ///   - origin: Where the player is hit.
    ///   - number: The player's entity number; the local player's own blood is hidden from their view.
    mutating func bleed(at origin: Vector3, entity number: Int32) {
        if variable(.blood).integer == 0 { return }
        let index = localEntities.allocate()
        var entity = localEntities[index]
        entity.kind = .explosion
        entity.startTime = view.time
        entity.endTime = entity.startTime + 500
        entity.renderEntity.origin = origin
        entity.renderEntity.type = RenderEntityKind.sprite.rawValue
        entity.renderEntity.rotation = Float(random.next() % 360)
        entity.renderEntity.radius = 24
        entity.renderEntity.customShader = level.media.shaders.bloodExplosionShader
        if number == view.snapshot?.player.clientNumber {
            entity.renderEntity.effects |= RenderFlags.thirdPerson
        }
        localEntities[index] = entity
    }
}
