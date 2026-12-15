// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Returns the axes of a player's legs, torso and head: the legs and torso swing toward the way the
    /// player moves, and each part's axis is relative to the part below (`CG_PlayerAngles`, `cg_players.c`).
    ///
    /// - Parameter slot: The player's slot in ``entities``, whose swing state changes.
    /// - Returns: The legs' axis in the world, the torso's relative to the legs, the head's relative to the
    ///   torso.
    /// - Throws: `EngineError.drop(_:)` when the player's movement direction is out of range.
    mutating func playerAngles(slot: Int) throws(EngineError) -> (legs: Axis, torso: Axis, head: Axis) {
        let state = entities[slot].currentState
        var player = entities[slot].player
        var head = entities[slot].lerpAngles
        head.y = ClientMath.angleMod(head.y)
        var legs = Vector3.zero
        var torso = Vector3.zero
        if state.legsAnimation & ~Animation.toggleBit != Animation.legsIdle.rawValue
            || state.torsoAnimation & ~Animation.toggleBit != Animation.torsoStand.rawValue
        {
            player.torso.isYawing = true
            player.torso.isPitching = true
            player.legs.isYawing = true
        }
        var direction = 0
        if !EntityFlags(rawValue: state.entityFlags).contains(.dead) {
            let value = Int32(truncating: state.angles2.y)
            if value < 0 || value > 7 { throw error("Bad player movement angle") }
            direction = Int(value)
        }
        legs.y = head.y + Float(Self.movementOffsets[direction])
        torso.y = head.y + 0.25 * Float(Self.movementOffsets[direction])
        let swingSpeed = variable(.swingSpeed).value
        swingAngle(
            to: torso.y, swingTolerance: 25, clampTolerance: 90, speed: swingSpeed, angle: &player.torso.yawAngle,
            isSwinging: &player.torso.isYawing)
        swingAngle(
            to: legs.y, swingTolerance: 40, clampTolerance: 90, speed: swingSpeed, angle: &player.legs.yawAngle,
            isSwinging: &player.legs.isYawing)
        torso.y = player.torso.yawAngle
        legs.y = player.legs.yawAngle
        let pitch = head.x > 180 ? (-360 + head.x) * 0.75 : head.x * 0.75
        swingAngle(
            to: pitch, swingTolerance: 15, clampTolerance: 30, speed: 0.1, angle: &player.torso.pitchAngle,
            isSwinging: &player.torso.isPitching)
        torso.x = player.torso.pitchAngle
        let client = state.clientNumber
        let information: ClientInformation? =
            client >= 0 && client < Int32(Self.clientCount) ? level.clients[Int(client)] : nil
        if information?.hasFixedTorso == true { torso.x = 0 }
        var velocity = state.position.delta
        var speed = velocity.normalize()
        if speed != 0 {
            speed *= 0.05
            let axis = ClientMath.axis(of: legs)
            legs.z -= speed * velocity.dot(axis.left)
            legs.x += speed * velocity.dot(axis.forward)
        }
        if information?.hasFixedLegs == true {
            legs = Vector3(0, torso.y, 0)
        }
        entities[slot].player = player
        addPainTwitch(slot: slot, torso: &torso)
        head = ClientMath.anglesSubtract(head, torso)
        torso = ClientMath.anglesSubtract(torso, legs)
        return (ClientMath.axis(of: legs), ClientMath.axis(of: torso), ClientMath.axis(of: head))
    }

    /// Rolls a player's torso to one side for a moment after a hurt (`CG_AddPainTwitch`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - slot: The player's slot in ``entities``.
    ///   - torso: The torso's angles, rolled in place.
    private func addPainTwitch(slot: Int, torso: inout Vector3) {
        let player = entities[slot].player
        let elapsed = view.time - player.painTime
        if elapsed >= Self.painTwitchTime { return }
        let fraction = 1 - Float(elapsed) / Float(Self.painTwitchTime)
        if player.painDirection != 0 {
            torso.z += 20 * fraction
        } else {
            torso.z -= 20 * fraction
        }
    }

    /// How far the legs turn from the view for each of the eight movement directions, in degrees.
    static let movementOffsets: [Int32] = [0, 22, 45, -22, 0, 22, -45, -22]

    /// How long a hurt player's torso twitches, in milliseconds (`PAIN_TWITCH_TIME`).
    static let painTwitchTime: Int32 = 200
}
