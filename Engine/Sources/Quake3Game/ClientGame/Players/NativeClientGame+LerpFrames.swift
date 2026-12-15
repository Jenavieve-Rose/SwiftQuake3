// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Starts an animation in a part's frame state (`CG_SetLerpFrameAnimation`, `cg_players.c`).
    ///
    /// The animation is kept as its number in the player's ``ClientInformation/animations``, which id keeps
    /// as a pointer into the same table.
    ///
    /// - Parameters:
    ///   - information: The player, whose animations give the range.
    ///   - frames: The part's frame state.
    ///   - animation: The animation's number, with the toggle bit.
    /// - Throws: `EngineError.drop(_:)` when the number names no animation.
    private func setAnimation(
        _ information: ClientInformation, frames: inout LerpFrame, animation: Int32
    ) throws(EngineError) {
        frames.animationNumber = animation
        let number = animation & ~Animation.toggleBit
        guard information.animations.indices.contains(Int(number)) else {
            throw error("Bad animation number: %i", .integer(number))
        }
        frames.animation = Int(number)
        frames.animationTime = frames.frameTime + information.animations[Int(number)].initialLerp
        if variable(.debugAnimation).integer != 0 { print("Anim: %i\n", .integer(number)) }
    }

    /// Moves a part's animation on to this frame, looping or holding its last frame at the end
    /// (`CG_RunLerpFrame`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - information: The player.
    ///   - frames: The part's frame state.
    ///   - animation: The animation the snapshot asks for, with the toggle bit.
    ///   - speedScale: How much faster than normal it plays; 1.5 with haste.
    /// - Throws: `EngineError.drop(_:)` when the animation's number is out of range.
    func runLerpFrame(
        _ information: ClientInformation, frames: inout LerpFrame, animation: Int32, speedScale: Float
    ) throws(EngineError) {
        if variable(.animationSpeed).integer == 0 {
            frames.oldFrame = 0
            frames.frame = 0
            frames.backLerp = 0
            return
        }
        if animation != frames.animationNumber || frames.animation == nil {
            try setAnimation(information, frames: &frames, animation: animation)
        }
        if view.time >= frames.frameTime {
            frames.oldFrame = frames.frame
            frames.oldFrameTime = frames.frameTime
            let range = information.animations[frames.animation ?? 0]
            if range.frameLerp == 0 { return }
            frames.frameTime =
                view.time < frames.animationTime ? frames.animationTime : frames.oldFrameTime + range.frameLerp
            var frame = (frames.frameTime - frames.animationTime) / range.frameLerp
            frame = Int32(truncating: Float(frame) * speedScale)
            let frameCount = range.isFlipFlop ? range.frameCount * 2 : range.frameCount
            if frame >= frameCount {
                frame -= frameCount
                if range.loopFrameCount != 0 {
                    frame %= range.loopFrameCount
                    frame += range.frameCount - range.loopFrameCount
                } else {
                    frame = frameCount - 1
                    frames.frameTime = view.time
                }
            }
            if range.isReversed {
                frames.frame = range.firstFrame + range.frameCount - 1 - frame
            } else if range.isFlipFlop, frame >= range.frameCount {
                frames.frame = range.firstFrame + range.frameCount - 1 - frame % range.frameCount
            } else {
                frames.frame = range.firstFrame + frame
            }
            if view.time > frames.frameTime {
                frames.frameTime = view.time
                if variable(.debugAnimation).integer != 0 { print("Clamp lf->frameTime\n") }
            }
        }
        if frames.frameTime > view.time + 200 { frames.frameTime = view.time }
        if frames.oldFrameTime > view.time { frames.oldFrameTime = view.time }
        if frames.frameTime == frames.oldFrameTime {
            frames.backLerp = 0
        } else {
            frames.backLerp =
                1 - Float(view.time - frames.oldFrameTime) / Float(frames.frameTime - frames.oldFrameTime)
        }
    }

    /// Starts a part's animation from its first frame now (`CG_ClearLerpFrame`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - information: The player.
    ///   - frames: The part's frame state.
    ///   - animation: The animation's number, with the toggle bit.
    /// - Throws: `EngineError.drop(_:)` when the number names no animation.
    func clearLerpFrame(
        _ information: ClientInformation, frames: inout LerpFrame, animation: Int32
    ) throws(EngineError) {
        frames.frameTime = view.time
        frames.oldFrameTime = view.time
        try setAnimation(information, frames: &frames, animation: animation)
        frames.frame = information.animations[frames.animation ?? 0].firstFrame
        frames.oldFrame = frames.frame
    }

    /// Runs a player's legs and torso animations for this frame (`CG_PlayerAnimation`, `cg_players.c`).
    ///
    /// Idle legs that are turning play the turning animation instead.
    ///
    /// - Parameter slot: The player's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when an animation's number is out of range.
    mutating func runPlayerAnimation(slot: Int) throws(EngineError) {
        if variable(.noPlayerAnimations).integer != 0 { return }
        let state = entities[slot].currentState
        let speedScale: Float = state.powerups & (1 << Powerup.haste.rawValue) != 0 ? 1.5 : 1
        let information = level.clients[Int(state.clientNumber) & (Self.clientCount - 1)]
        var player = entities[slot].player
        let isIdle = state.legsAnimation & ~Animation.toggleBit == Animation.legsIdle.rawValue
        let legs = player.legs.isYawing && isIdle ? Animation.legsTurn.rawValue : state.legsAnimation
        try runLerpFrame(information, frames: &player.legs, animation: legs, speedScale: speedScale)
        try runLerpFrame(information, frames: &player.torso, animation: state.torsoAnimation, speedScale: speedScale)
        entities[slot].player = player
    }

    /// Turns an angle toward a destination at a speed that grows with the gap, once the gap passes a
    /// tolerance, and never lets it lag by more than a clamp (`CG_SwingAngles`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - destination: The angle to turn to, in degrees.
    ///   - swingTolerance: The gap that starts the swing.
    ///   - clampTolerance: The largest gap allowed.
    ///   - speed: The speed, in degrees a millisecond at a scale of 1.
    ///   - angle: The angle, turned in place.
    ///   - isSwinging: Whether the angle is swinging, updated in place.
    func swingAngle(
        to destination: Float, swingTolerance: Float, clampTolerance: Float, speed: Float, angle: inout Float,
        isSwinging: inout Bool
    ) {
        if !isSwinging {
            let swing = ClientMath.angleSubtract(angle, destination)
            if swing > swingTolerance || swing < -swingTolerance { isSwinging = true }
        }
        if !isSwinging { return }
        var swing = ClientMath.angleSubtract(destination, angle)
        let gap = abs(swing)
        let scale: Float = gap < swingTolerance * 0.5 ? 0.5 : gap < swingTolerance ? 1 : 2
        if swing >= 0 {
            var move = Float(view.frameTime) * scale * speed
            if move >= swing {
                move = swing
                isSwinging = false
            }
            angle = ClientMath.angleMod(angle + move)
        } else if swing < 0 {
            var move = Float(view.frameTime) * scale * -speed
            if move <= swing {
                move = swing
                isSwinging = false
            }
            angle = ClientMath.angleMod(angle + move)
        }
        swing = ClientMath.angleSubtract(destination, angle)
        if swing > clampTolerance {
            angle = ClientMath.angleMod(destination - (clampTolerance - 1))
        } else if swing < -clampTolerance {
            angle = ClientMath.angleMod(destination + (clampTolerance - 1))
        }
    }
}
