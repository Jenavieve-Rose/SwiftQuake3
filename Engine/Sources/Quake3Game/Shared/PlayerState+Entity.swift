// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
public import Quake3Networking

extension PlayerState {
    /// Gives the player a jump pad's velocity, with its sound the first frame on it (`BG_TouchJumpPad`,
    /// `bg_misc.c`).
    ///
    /// Only a normal player without flight is thrown. The sound's parameter is 0 for a pad that throws at less
    /// than 45 degrees up or down and 1 for a steeper one.
    ///
    /// ```swift
    /// player.touchJumpPad(pad)
    /// ```
    ///
    /// - Parameter pad: The jump pad's entity, whose `origin2` is the velocity it gives.
    public mutating func touchJumpPad(_ pad: EntityState) {
        guard movementType == MovementType.normal.rawValue, self[.flight] == 0 else { return }
        if jumpPadEntity != pad.number {  // not on this pad the frame before
            let pitch = abs(GameMath.normalized180(GameMath.angles(of: pad.origin2).x))
            addPredictableEvent(.jumpPad, parameter: pitch < 45 ? 0 : 1)
        }
        jumpPadEntity = pad.number
        jumpPadFrame = movementFrameCount
        velocity = pad.origin2
    }

    /// Writes the player into its entity, which other clients see (`BG_PlayerStateToEntityState` and
    /// `BG_PlayerStateToEntityStateExtraPolate`, `bg_misc.c`).
    ///
    /// The server does this after each command, a client after predicting. Fields of `entity` that a player
    /// doesn't set keep their values. The next predictable event not yet sent goes with it, which is why the
    /// player changes too. With `extrapolationTime` the entity moves on in a straight line for up to 50
    /// milliseconds from that time, as clients extrapolate a player between snapshots; without it they
    /// interpolate.
    ///
    /// ```swift
    /// player.write(into: &entity, snapping: true)
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The entity to write.
    ///   - extrapolationTime: The time the player's command ran to, or `nil` to interpolate.
    ///   - snapping: Whether to cut the origin and angles to whole numbers, as the bytecode's `SnapVector` does,
    ///     so that they cost less to send.
    public mutating func write(
        into entity: inout EntityState, extrapolatingFrom extrapolationTime: Int32? = nil,
        snapping: Bool
    ) {
        let isInvisible =
            movementType == MovementType.intermission.rawValue || movementType == MovementType.spectator.rawValue
            || self[.health] <= GameRules.gibHealth
        entity.entityType = (isInvisible ? EntityType.invisible : EntityType.player).rawValue
        entity.number = clientNumber
        if let extrapolationTime {
            entity.position.motion = .linearStop
            entity.position.time = extrapolationTime
            entity.position.duration = 50  // 1000 / sv_fps at its default of 20
        } else {
            entity.position.motion = .interpolate
        }
        entity.position.base = snapping ? GameMath.truncated(origin) : origin
        entity.position.delta = velocity  // also the direction a carried flag streams
        entity.rotation.motion = .interpolate
        entity.rotation.base = snapping ? GameMath.truncated(viewAngles) : viewAngles
        entity.angles2.y = Float(movementDirection)
        entity.legsAnimation = legsAnimation
        entity.torsoAnimation = torsoAnimation
        entity.clientNumber = clientNumber  // a body keeps naming its player's configuration
        var flags = effects
        if self[.health] <= 0 { flags.insert(.dead) } else { flags.remove(.dead) }
        entity.entityFlags = flags.rawValue
        if externalEvent != 0 {
            entity.event = externalEvent
            entity.eventParameter = externalEventParameter
        } else if entityEventSequence < eventSequence {
            if entityEventSequence < eventSequence &- GameRules.playerEventCount {
                entityEventSequence = eventSequence &- GameRules.playerEventCount
            }
            let slot = Int(entityEventSequence & (GameRules.playerEventCount - 1))
            entity.event = events[slot] | (entityEventSequence & 3) << 8
            entity.eventParameter = eventParameters[slot]
            entityEventSequence &+= 1
        }
        entity.weapon = weapon
        entity.groundEntity = groundEntity
        entity.powerups = (0..<16).reduce(0) { bits, index in powerups[index] != 0 ? bits | 1 << index : bits }
        entity.loopSound = loopSound
        entity.generic1 = generic1
    }
}
