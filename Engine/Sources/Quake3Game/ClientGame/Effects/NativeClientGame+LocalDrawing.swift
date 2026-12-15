// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Returns what is left of a local entity's life, from 1 down to 0.
    ///
    /// - Parameter entity: The entity.
    /// - Returns: The remaining milliseconds times ``LocalEntity/lifeRate``.
    private func life(_ entity: LocalEntity) -> Float { Float(entity.endTime - view.time) * entity.lifeRate }

    /// Draws a model whose colour fades to black (`CG_AddFadeRGB`, `cg_localents.c`).
    ///
    /// - Parameter index: The entity's slot.
    mutating func addFadeColour(_ index: Int) {
        var entity = localEntities[index]
        let scale = life(entity) * 0xff
        entity.renderEntity.shaderColour = SIMD4(
            RenderEntity.colourByte(entity.colour.x * scale), RenderEntity.colourByte(entity.colour.y * scale),
            RenderEntity.colourByte(entity.colour.z * scale), RenderEntity.colourByte(entity.colour.w * scale))
        localEntities[index] = entity
        services.addEntity(entity.renderEntity)
    }

    /// Draws a sprite that moves, grows and fades, or fades in, freeing it once the view is inside it
    /// (`CG_AddMoveScaleFade`).
    ///
    /// - Parameter index: The entity's slot.
    mutating func addMoveScaleFade(_ index: Int) {
        var entity = localEntities[index]
        let fraction: Float
        if entity.fadeInTime > entity.startTime && view.time < entity.fadeInTime {
            fraction = 1 - Float(entity.fadeInTime - view.time) / Float(entity.fadeInTime - entity.startTime)
        } else {
            fraction = life(entity)
        }
        entity.renderEntity.shaderColour.w = RenderEntity.colourByte(0xff * fraction * entity.colour.w)
        if !entity.flags.contains(.keepsSize) {
            entity.renderEntity.radius = entity.radius * (1 - fraction) + 8
        }
        entity.renderEntity.origin = entity.position.position(at: view.time)
        localEntities[index] = entity
        if (entity.renderEntity.origin - view.renderView.origin).length < entity.radius {
            localEntities.free(index)
            return
        }
        services.addEntity(entity.renderEntity)
    }

    /// Draws a sprite that grows and fades where it is (`CG_AddScaleFade`).
    ///
    /// - Parameter index: The entity's slot.
    mutating func addScaleFade(_ index: Int) {
        var entity = localEntities[index]
        let fraction = life(entity)
        entity.renderEntity.shaderColour.w = RenderEntity.colourByte(0xff * fraction * entity.colour.w)
        entity.renderEntity.radius = entity.radius * (1 - fraction) + 8
        localEntities[index] = entity
        if (entity.renderEntity.origin - view.renderView.origin).length < entity.radius {
            localEntities.free(index)
            return
        }
        services.addEntity(entity.renderEntity)
    }

    /// Draws a sprite that falls, grows and fades (`CG_AddFallScaleFade`).
    ///
    /// - Parameter index: The entity's slot.
    mutating func addFallScaleFade(_ index: Int) {
        var entity = localEntities[index]
        let fraction = life(entity)
        entity.renderEntity.shaderColour.w = RenderEntity.colourByte(0xff * fraction * entity.colour.w)
        entity.renderEntity.origin.z = entity.position.base.z - (1 - fraction) * entity.position.delta.z
        entity.renderEntity.radius = entity.radius * (1 - fraction) + 16
        localEntities[index] = entity
        if (entity.renderEntity.origin - view.renderView.origin).length < entity.radius {
            localEntities.free(index)
            return
        }
        services.addEntity(entity.renderEntity)
    }

    /// Returns the strength of an explosion's light: full for the first half of its life, then fading.
    ///
    /// - Parameter entity: The explosion.
    /// - Returns: The light's intensity.
    private func explosionLight(_ entity: LocalEntity) -> Float {
        var light = Float(view.time - entity.startTime) / Float(entity.endTime - entity.startTime)
        light = light < 0.5 ? 1 : 1 - (light - 0.5) * 2
        return entity.light * light
    }

    /// Draws an explosion's model and its light (`CG_AddExplosion`).
    ///
    /// - Parameter index: The entity's slot.
    mutating func addExplosion(_ index: Int) {
        let entity = localEntities[index]
        services.addEntity(entity.renderEntity)
        if entity.light != 0 {
            services.addLight(
                at: entity.renderEntity.origin, intensity: explosionLight(entity), colour: entity.lightColour)
        }
    }

    /// Draws an explosion's sprite, growing and fading, and its light (`CG_AddSpriteExplosion`).
    ///
    /// - Parameter index: The entity's slot.
    mutating func addSpriteExplosion(_ index: Int) {
        let entity = localEntities[index]
        var drawn = entity.renderEntity
        var fraction = Float(entity.endTime - view.time) / Float(entity.endTime - entity.startTime)
        if fraction > 1 { fraction = 1 }
        drawn.shaderColour = SIMD4(0xff, 0xff, 0xff, RenderEntity.colourByte(0xff * fraction * 0.33))
        drawn.type = RenderEntityKind.sprite.rawValue
        drawn.radius = 42 * (1 - fraction) + 30
        services.addEntity(drawn)
        if entity.light != 0 {
            services.addLight(at: drawn.origin, intensity: explosionLight(entity), colour: entity.lightColour)
        }
    }

    /// Draws a score rising and swaying over a player, one sprite for each digit (`CG_AddScorePlum`).
    ///
    /// The colour shows the score: red below 0, white below 2, green, yellow from 10, blue from 20 and
    /// magenta from 50. The score is the entity's radius.
    ///
    /// - Parameter index: The entity's slot.
    mutating func addScorePlum(_ index: Int) {
        var entity = localEntities[index]
        let fraction = life(entity)
        var score = Int32(truncating: entity.radius)
        var colour = SIMD4<UInt8>(0xff, 0xff, 0xff, entity.renderEntity.shaderColour.w)
        if score < 0 {
            colour.y = 0x11
            colour.z = 0x11
        } else if score >= 50 {
            colour.y = 0
        } else if score >= 20 {
            colour.x = 0
            colour.y = 0
        } else if score >= 10 {
            colour.z = 0
        } else if score >= 2 {
            colour.x = 0
            colour.z = 0
        }
        colour.w = fraction < 0.25 ? RenderEntity.colourByte(0xff * 4 * fraction) : 0xff
        entity.renderEntity.shaderColour = colour
        entity.renderEntity.radius = Self.numberSize / 2
        var origin = entity.position.base
        origin.z += 110 - fraction * 100
        let toView = view.renderView.origin - origin
        var across = toView.cross(Vector3(0, 0, 1))
        across.normalize()
        origin = ClientMath.multiplyAdd(origin, -10 + 20 * GameMath.sine(fraction * 2 * GameMath.pi), across)
        localEntities[index] = entity
        if (origin - view.renderView.origin).length < 20 {
            localEntities.free(index)
            return
        }
        let isNegative = score < 0
        if isNegative { score = -score }
        var digits: [Int] = []
        repeat {
            digits.append(Int(score % 10))
            score /= 10
        } while score != 0
        if isNegative { digits.append(10) }
        let count = digits.count
        for position in 0..<count {
            entity.renderEntity.origin = ClientMath.multiplyAdd(
                origin, (Float(count) / 2 - Float(position)) * Self.numberSize, across)
            entity.renderEntity.customShader = level.media.shaders.numbers[digits[count - 1 - position]]
            services.addEntity(entity.renderEntity)
        }
        localEntities[index] = entity
    }

    /// The size of a score plum's digits (`NUMBER_SIZE`).
    static let numberSize: Float = 8
}
