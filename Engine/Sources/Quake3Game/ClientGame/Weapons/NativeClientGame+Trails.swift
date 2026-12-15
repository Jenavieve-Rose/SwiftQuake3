// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the trail a missile leaves, by its weapon's ``WeaponInformation/missileTrail``.
    ///
    /// - Parameters:
    ///   - slot: The missile's slot in ``entities``.
    ///   - weapon: Its weapon's media.
    /// - Throws: `EngineError` when a point's contents can't be read.
    mutating func missileTrail(slot: Int, weapon: WeaponInformation) throws(EngineError) {
        switch weapon.missileTrail {
        case .none: break
        case .rocket, .grenade: try rocketTrail(slot: slot, weapon: weapon)
        case .plasma: try plasmaTrail(slot: slot, weapon: weapon)
        case .grapple: grappleTrail(slot: slot)
        }
    }

    /// Leaves puffs of smoke every 50 milliseconds behind a rocket or grenade, or bubbles under water
    /// (`CG_RocketTrail` and `CG_GrenadeTrail`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - slot: The missile's slot in ``entities``.
    ///   - weapon: Its weapon's media.
    /// - Throws: `EngineError` when a point's contents can't be read.
    private mutating func rocketTrail(slot: Int, weapon: WeaponInformation) throws(EngineError) {
        if variable(.noProjectileTrail).integer != 0 { return }
        let step: Int32 = 50
        let path = entities[slot].currentState.position
        let startTime = entities[slot].trailTime
        var time = step * ((startTime + step) / step)
        let origin = path.position(at: view.time)
        let contents = try pointContents(at: origin, skipping: -1)
        if path.motion == .stationary {
            entities[slot].trailTime = view.time
            return
        }
        let lastPosition = path.position(at: entities[slot].trailTime)
        let lastContents = try pointContents(at: lastPosition, skipping: -1)
        entities[slot].trailTime = view.time
        if !contents.isDisjoint(with: [.water, .slime, .lava]) {
            if contents.intersection(lastContents).contains(.water) {
                bubbleTrail(from: lastPosition, to: origin, spacing: 8)
            }
            return
        }
        while time <= entities[slot].trailTime {
            let puff = smokePuff(
                at: path.position(at: time), velocity: .zero, radius: weapon.trailRadius,
                colour: SIMD4(1, 1, 1, 0.33), duration: weapon.trailTime, startTime: time, fadeInTime: 0, flags: [],
                shader: level.media.shaders.smokePuffShader)
            localEntities[puff].kind = .scaleFade
            time += step
        }
    }

    /// Sheds a glowing ring behind a plasma ball, unless `cg_oldPlasma` is on (`CG_PlasmaTrail`).
    ///
    /// The ring has no life rate, so it is drawn clear until it goes, as in id.
    ///
    /// - Parameters:
    ///   - slot: The ball's slot in ``entities``.
    ///   - weapon: The plasma gun's media.
    /// - Throws: `EngineError` when a point's contents can't be read.
    private mutating func plasmaTrail(slot: Int, weapon: WeaponInformation) throws(EngineError) {
        if variable(.noProjectileTrail).integer != 0 || variable(.oldPlasma).integer != 0 { return }
        let origin = entities[slot].currentState.position.position(at: view.time)
        let index = localEntities.allocate()
        var entity = localEntities[index]
        let velocityX = 60 - 120 * random.signedFraction()
        let velocityY = 40 - 80 * random.signedFraction()
        let velocityZ = 100 - 200 * random.signedFraction()
        entity.kind = .moveScaleFade
        entity.flags = .tumbles
        entity.startTime = view.time
        entity.endTime = entity.startTime + 600
        entity.position.motion = .gravity
        entity.position.time = view.time
        let axis = ClientMath.axis(of: entities[slot].lerpAngles)
        entity.renderEntity.origin = origin + Self.rotated(Vector3(2, 2, 2), by: axis)
        entity.position.base = entity.renderEntity.origin
        var waterScale: Float = 1
        if try pointContents(at: entity.renderEntity.origin, skipping: -1).contains(.water) { waterScale = 0.10 }
        entity.position.delta = Self.rotated(Vector3(velocityX, velocityY, velocityZ), by: axis) * waterScale
        entity.renderEntity.axis = .identity
        entity.renderEntity.shaderTime = Float(view.time) / 1000
        entity.renderEntity.type = RenderEntityKind.sprite.rawValue
        entity.renderEntity.radius = 0.25
        entity.renderEntity.customShader = level.media.shaders.railRingsShader
        entity.bounceFactor = 0.3
        let colour = weapon.flashLightColour
        entity.renderEntity.shaderColour = SIMD4(
            RenderEntity.colourByte(colour.x * 63), RenderEntity.colourByte(colour.y * 63),
            RenderEntity.colourByte(colour.z * 63), 63)
        entity.colour = SIMD4(colour.x * 0.2, colour.y * 0.2, colour.z * 0.2, 0.25)
        entity.angles.motion = .linear
        entity.angles.time = view.time
        let pitch = Float(random.next() & 31)
        let yaw = Float(random.next() & 31)
        let roll = Float(random.next() & 31)
        entity.angles.base = Vector3(pitch, yaw, roll)
        entity.angles.delta = Vector3(1, 0.5, 0)
        localEntities[index] = entity
    }

    /// Draws the grappling hook's beam from its owner's hand to the hook (`CG_GrappleTrail`, `cg_weapons.c`).
    ///
    /// - Parameter slot: The hook's slot in ``entities``.
    mutating func grappleTrail(slot: Int) {
        let state = entities[slot].currentState
        let origin = state.position.position(at: view.time)
        entities[slot].trailTime = view.time
        let owner = entities[Int(state.otherEntity) & (Self.entityCount - 1)]
        var beam = RenderEntity()
        beam.origin = owner.lerpOrigin
        beam.origin.z += 26
        let up = GameMath.directions(of: owner.lerpAngles).up
        beam.origin = ClientMath.multiplyAdd(beam.origin, -6, up)
        beam.oldOrigin = origin
        if beam.origin.distance(to: beam.oldOrigin) < 64 { return }
        beam.type = RenderEntityKind.lightning.rawValue
        beam.customShader = level.media.shaders.lightningShader
        beam.axis = .identity
        beam.shaderColour = SIMD4(repeating: 0xff)
        services.addEntity(beam)
    }

    /// Draws a railgun shot's core and, unless `cg_oldRail` is on, its spiral of rings
    /// (`CG_RailTrail`, `cg_weapons.c`).
    ///
    /// - Parameters:
    ///   - information: The shooter, whose colours colour the core and the rings.
    ///   - start: The muzzle; lowered by 4 units, as id lowers the caller's vector.
    ///   - end: Where the shot stopped.
    mutating func railTrail(_ information: ClientInformation, start: inout Vector3, end: Vector3) {
        start.z -= 4
        var move = start
        var direction = end - start
        let length = direction.normalize()
        let perpendicular = ClientMath.perpendicular(to: direction)
        let spiral = (0..<36).map { ClientMath.rotate(perpendicular, around: direction, degrees: Float($0 * 10)) }
        let index = localEntities.allocate()
        var core = localEntities[index]
        core.kind = .fadeColour
        core.startTime = view.time
        core.endTime = Int32(truncating: Float(view.time) + variable(.railTrailTime).value)
        core.lifeRate = 1 / Float(core.endTime - core.startTime)
        core.renderEntity.shaderTime = Float(view.time) / 1000
        core.renderEntity.type = RenderEntityKind.railCore.rawValue
        core.renderEntity.customShader = level.media.shaders.railCoreShader
        core.renderEntity.origin = start
        core.renderEntity.oldOrigin = end
        core.renderEntity.shaderColour = Self.railColour(information.colour1)
        core.colour = SIMD4(information.colour1 * 0.75, 1)
        core.renderEntity.axis = .identity
        move = ClientMath.multiplyAdd(move, 20, direction)
        direction *= Self.railSpacing
        if variable(.oldRail).integer != 0 {
            core.renderEntity.origin.z -= 8
            core.renderEntity.oldOrigin.z -= 8
            localEntities[index] = core
            return
        }
        localEntities[index] = core
        var skip: Int32 = -1
        var turn = 18
        var step: Int32 = 0
        while Float(step) < length {
            if step != skip {
                skip = step + Self.railSpacing32
                let ringIndex = localEntities.allocate()
                var ring = localEntities[ringIndex]
                ring.flags = .keepsSize
                ring.kind = .moveScaleFade
                ring.startTime = view.time
                ring.endTime = view.time + (step >> 1) + 600
                ring.lifeRate = 1 / Float(ring.endTime - ring.startTime)
                ring.renderEntity.shaderTime = Float(view.time) / 1000
                ring.renderEntity.type = RenderEntityKind.sprite.rawValue
                ring.renderEntity.radius = 1.1
                ring.renderEntity.customShader = level.media.shaders.railRingsShader
                ring.renderEntity.shaderColour = Self.railColour(information.colour2)
                ring.colour = SIMD4(information.colour2 * 0.75, 1)
                ring.position.motion = .linear
                ring.position.time = view.time
                ring.position.base = ClientMath.multiplyAdd(move, 4, spiral[turn])
                ring.position.delta = spiral[turn] * 6
                localEntities[ringIndex] = ring
            }
            move += direction
            turn = (turn + 1) % 36
            step += Self.railSpacing32
        }
    }

    /// Returns a player's colour as a railgun shot's shader colour, opaque.
    ///
    /// - Parameter colour: The colour, each component from 0 to 1.
    /// - Returns: The bytes.
    private static func railColour(_ colour: Vector3) -> SIMD4<UInt8> {
        SIMD4(
            RenderEntity.colourByte(colour.x * 255), RenderEntity.colourByte(colour.y * 255),
            RenderEntity.colourByte(colour.z * 255), 255)
    }

    /// The distance between a railgun shot's rings (`SPACING`).
    static let railSpacing: Float = 5

    /// The same distance as an integer, the step of the rings' loop.
    static let railSpacing32: Int32 = 5
}
