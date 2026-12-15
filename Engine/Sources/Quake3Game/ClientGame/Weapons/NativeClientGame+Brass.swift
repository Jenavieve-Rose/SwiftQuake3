// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Returns a vector given in an axis's frame turned into the world's, each component summed in id's order.
    ///
    /// ```swift
    /// let offset = Self.rotated(Vector3(8, -4, 24), by: axis)
    /// ```
    ///
    /// - Parameters:
    ///   - vector: The vector's forward, left and up parts.
    ///   - axis: The frame.
    /// - Returns: The vector in the world.
    static func rotated(_ vector: Vector3, by axis: Axis) -> Vector3 {
        var result = Vector3.zero
        for index in 0..<3 {
            result[index] = vector.x * axis.forward[index] + vector.y * axis.left[index] + vector.z * axis.up[index]
        }
        return result
    }

    /// Throws the shells a weapon ejects when it fires, if `cg_brassTime` is above 0.
    ///
    /// - Parameters:
    ///   - kind: The weapon's shells.
    ///   - slot: The slot in ``entities`` of the player firing.
    /// - Throws: `EngineError` when the point's contents can't be read.
    mutating func ejectBrass(_ kind: BrassKind, slot: Int) throws(EngineError) {
        switch kind {
        case .none: break
        case .machineGun: try machineGunEjectBrass(slot: slot)
        case .shotgun: try shotgunEjectBrass(slot: slot)
        }
    }

    /// Throws one machine-gun shell to the player's right (`CG_MachineGunEjectBrass`, `cg_weapons.c`).
    ///
    /// - Parameter slot: The slot in ``entities`` of the player firing.
    /// - Throws: `EngineError` when the point's contents can't be read.
    private mutating func machineGunEjectBrass(slot: Int) throws(EngineError) {
        let brassTime = variable(.brassTime).integer
        if brassTime <= 0 { return }
        let index = localEntities.allocate()
        var entity = localEntities[index]
        var velocity = Vector3.zero
        velocity.y = -50 + 40 * random.signedFraction()
        velocity.z = 100 + 50 * random.signedFraction()
        entity.kind = .fragment
        entity.startTime = view.time
        entity.endTime = Int32(
            truncating: Float(entity.startTime + brassTime) + Float(brassTime / 4) * random.fraction())
        entity.position.motion = .gravity
        entity.position.time = view.time - (random.next() & 15)
        let axis = ClientMath.axis(of: entities[slot].lerpAngles)
        entity.renderEntity.origin = entities[slot].lerpOrigin + Self.rotated(Vector3(8, -4, 24), by: axis)
        entity.position.base = entity.renderEntity.origin
        var waterScale: Float = 1
        if try pointContents(at: entity.renderEntity.origin, skipping: -1).contains(.water) { waterScale = 0.10 }
        entity.position.delta = Self.rotated(velocity, by: axis) * waterScale
        entity.renderEntity.axis = .identity
        entity.renderEntity.model = level.media.models.machinegunBrassModel
        entity.bounceFactor = 0.4 * waterScale
        tumble(&entity, spin: Vector3(2, 1, 0))
        localEntities[index] = entity
    }

    /// Throws two shotgun shells, one each side (`CG_ShotgunEjectBrass`, `cg_weapons.c`).
    ///
    /// - Parameter slot: The slot in ``entities`` of the player firing.
    /// - Throws: `EngineError` when a point's contents can't be read.
    private mutating func shotgunEjectBrass(slot: Int) throws(EngineError) {
        let brassTime = variable(.brassTime).integer
        if brassTime <= 0 { return }
        for shell in 0..<2 {
            var waterScale: Float = 1
            let index = localEntities.allocate()
            var entity = localEntities[index]
            var velocity = Vector3.zero
            velocity.x = 60 + 60 * random.signedFraction()
            velocity.y = shell == 0 ? 40 + 10 * random.signedFraction() : -40 + 10 * random.signedFraction()
            velocity.z = 100 + 50 * random.signedFraction()
            entity.kind = .fragment
            entity.startTime = view.time
            entity.endTime = Int32(
                truncating: Float(entity.startTime + brassTime * 3) + Float(brassTime) * random.fraction())
            entity.position.motion = .gravity
            entity.position.time = view.time
            let axis = ClientMath.axis(of: entities[slot].lerpAngles)
            entity.renderEntity.origin = entities[slot].lerpOrigin + Self.rotated(Vector3(8, 0, 24), by: axis)
            entity.position.base = entity.renderEntity.origin
            if try pointContents(at: entity.renderEntity.origin, skipping: -1).contains(.water) { waterScale = 0.10 }
            entity.position.delta = Self.rotated(velocity, by: axis) * waterScale
            entity.renderEntity.axis = .identity
            entity.renderEntity.model = level.media.models.shotgunBrassModel
            entity.bounceFactor = 0.3
            tumble(&entity, spin: Vector3(1, 0.5, 0))
            localEntities[index] = entity
        }
    }

    /// Makes a fragment tumble from a random turn at a steady spin, bouncing silently with no mark.
    ///
    /// - Parameters:
    ///   - entity: The fragment.
    ///   - spin: Its spin, in degrees a second about each axis.
    private mutating func tumble(_ entity: inout LocalEntity, spin: Vector3) {
        entity.angles.motion = .linear
        entity.angles.time = view.time
        let pitch = Float(random.next() & 31)
        let yaw = Float(random.next() & 31)
        let roll = Float(random.next() & 31)
        entity.angles.base = Vector3(pitch, yaw, roll)
        entity.angles.delta = spin
        entity.flags = .tumbles
        entity.bounceSoundType = .brass
        entity.markType = .none
    }
}
