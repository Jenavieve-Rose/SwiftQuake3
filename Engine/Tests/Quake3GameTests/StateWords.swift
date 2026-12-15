// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport

/// The 32-bit words of game structures as the movement capture writes them: each word as eight lower-case
/// hexadecimal digits, in the order of the C structure's fields (`Words` in `Reference/id/movement.c`).
///
/// ```swift
/// let field = StateWords.hexadecimal(StateWords.words(of: player))
/// ```
enum StateWords {
    /// Returns words as the capture writes them.
    ///
    /// - Parameter words: The words.
    /// - Returns: Eight hexadecimal digits for each word, with nothing between.
    static func hexadecimal(_ words: [UInt32]) -> String { words.map(\.eightHexadecimalDigits).joined() }

    /// Returns the words of a vector.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The bit patterns of x, y and z.
    static func words(of vector: Vector3) -> [UInt32] {
        [vector.x.bitPattern, vector.y.bitPattern, vector.z.bitPattern]
    }

    /// Returns the words of whole numbers.
    ///
    /// - Parameter numbers: The numbers.
    /// - Returns: Their bit patterns.
    private static func words(_ numbers: Int32...) -> [UInt32] { numbers.map { UInt32(bitPattern: $0) } }

    /// Returns the words of a SIMD vector of whole numbers.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The bit pattern of each lane, in order.
    private static func words<Vector: SIMD>(of vector: Vector) -> [UInt32] where Vector.Scalar == Int32 {
        vector.indices.map { UInt32(bitPattern: vector[$0]) }
    }

    /// Returns the words of a player, in the order of `playerState_t` (`q_shared.h`).
    ///
    /// - Parameter player: The player.
    /// - Returns: 117 words.
    static func words(of player: PlayerState) -> [UInt32] {
        let p = player
        return words(p.commandTime, p.movementType, p.bobCycle, p.movementFlags, p.movementTime)
            + words(of: p.origin) + words(of: p.velocity) + words(p.weaponTime, p.gravity, p.speed)
            + words(of: p.deltaAngles)
            + words(p.groundEntity, p.legsTimer, p.legsAnimation, p.torsoTimer, p.torsoAnimation, p.movementDirection)
            + words(of: p.grapplePoint) + words(p.entityFlags, p.eventSequence) + words(of: p.events)
            + words(of: p.eventParameters)
            + words(p.externalEvent, p.externalEventParameter, p.externalEventTime, p.clientNumber, p.weapon)
            + words(p.weaponState)
            + words(of: p.viewAngles) + words(p.viewHeight, p.damageEvent, p.damageYaw, p.damagePitch, p.damageCount)
            + words(of: p.statistics) + words(of: p.persistent) + words(of: p.powerups) + words(of: p.ammunition)
            + words(p.generic1, p.loopSound, p.jumpPadEntity, p.ping, p.movementFrameCount, p.jumpPadFrame)
            + words(p.entityEventSequence)
    }

    /// Returns the words of a trajectory, in the order of `trajectory_t` (`q_shared.h`).
    ///
    /// - Parameter trajectory: The trajectory.
    /// - Returns: Nine words.
    static func words(of trajectory: Trajectory) -> [UInt32] {
        words(trajectory.kind, trajectory.time, trajectory.duration) + words(of: trajectory.base)
            + words(of: trajectory.delta)
    }

    /// Returns the words of an entity, in the order of `entityState_t` (`q_shared.h`).
    ///
    /// - Parameter entity: The entity.
    /// - Returns: 52 words.
    static func words(of entity: EntityState) -> [UInt32] {
        let e = entity
        return words(e.number, e.entityType, e.entityFlags) + words(of: e.position) + words(of: e.rotation)
            + words(e.time, e.time2) + words(of: e.origin) + words(of: e.origin2) + words(of: e.angles)
            + words(of: e.angles2)
            + words(e.otherEntity, e.otherEntity2, e.groundEntity, e.constantLight, e.loopSound, e.modelIndex)
            + words(e.modelIndex2, e.clientNumber, e.frame, e.solid, e.event, e.eventParameter, e.powerups, e.weapon)
            + words(e.legsAnimation, e.torsoAnimation, e.generic1)
    }
}
