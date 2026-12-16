// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Moving a menu's player model through its animations and turning its parts (`ui_players.c`).
extension NativeUserInterface {
    /// Moves the torso through a weapon change, and back to standing after a gesture or attack
    /// (`UI_TorsoSequencing`).
    ///
    /// - Parameter player: The player model.
    func sequenceTorso(_ player: inout PlayerModel) {
        let current = player.torsoAnimation & ~Animation.toggleBit
        if player.weapon != player.currentWeapon, current != Animation.torsoDrop.rawValue {
            player.torsoAnimationTimer = Self.weaponSwitchTime
            Self.forceTorsoAnimation(&player, Animation.torsoDrop.rawValue)
        }
        guard player.torsoAnimationTimer <= 0 else { return }
        switch current {
        case Animation.torsoGesture.rawValue, Animation.torsoAttack.rawValue, Animation.torsoAttack2.rawValue,
            Animation.torsoRaise.rawValue:
            Self.setTorsoAnimation(&player, Animation.torsoStand.rawValue)
        case Animation.torsoDrop.rawValue:
            setWeapon(&player, player.weapon)
            player.torsoAnimationTimer = Self.weaponSwitchTime
            Self.forceTorsoAnimation(&player, Animation.torsoRaise.rawValue)
        default:
            break
        }
    }

    /// Lifts the legs through a jump, then lands them and lets them idle (`UI_LegsSequencing`).
    ///
    /// - Parameter player: The player model.
    mutating func sequenceLegs(_ player: inout PlayerModel) {
        let current = player.legsAnimation & ~Animation.toggleBit
        if player.legsAnimationTimer > 0 {
            if current == Animation.legsJump.rawValue {
                // M_PI is a float constant in the bytecode; the division is in float.
                let fraction = GameMath.pi * Float(Self.jumpTime - player.legsAnimationTimer) / Float(Self.jumpTime)
                jumpHeight = Self.jumpHeightMaximum * GameMath.sine(fraction)
            }
            return
        }
        if current == Animation.legsJump.rawValue {
            Self.forceLegsAnimation(&player, Animation.legsLand.rawValue)
            player.legsAnimationTimer = Self.landTime
            jumpHeight = 0
            return
        }
        if current == Animation.legsLand.rawValue {
            Self.setLegsAnimation(&player, Animation.legsIdle.rawValue)
        }
    }

    /// Starts a part on a new animation from the time its current frame ends (`UI_SetLerpFrameAnimation`).
    ///
    /// - Parameters:
    ///   - player: The player model, whose animations are read.
    ///   - frame: The part's animation.
    ///   - animation: The ``Animation`` number, with its toggle bit.
    /// - Throws: `EngineError.drop(_:)` for a number that is not an animation.
    func setLerpFrameAnimation(_ player: PlayerModel, _ frame: inout LerpFrame, _ animation: Int32) throws(EngineError)
    {
        frame.animationNumber = animation
        let number = animation & ~Animation.toggleBit
        guard player.animations.indices.contains(Int(number)) else {
            throw error("Bad animation number: \(number)")
        }
        frame.animation = Int(number)
        frame.animationTime = frame.frameTime &+ player.animations[Int(number)].initialLerp
    }

    /// Moves a part to the frame of its animation at the player model's time and works out how far it is
    /// between frames (`UI_RunLerpFrame`).
    ///
    /// - Parameters:
    ///   - player: The player model, whose animations are read.
    ///   - frame: The part's animation.
    ///   - animation: The ``Animation`` number wanted, with its toggle bit.
    /// - Throws: `EngineError.drop(_:)` for a number that is not an animation.
    func runLerpFrame(_ player: PlayerModel, _ frame: inout LerpFrame, _ animation: Int32) throws(EngineError) {
        if animation != frame.animationNumber || frame.animation == nil {
            try setLerpFrameAnimation(player, &frame, animation)
        }
        let time = playerTime
        if time >= frame.frameTime, let index = frame.animation {
            let range = player.animations[index]
            frame.oldFrame = frame.frame
            frame.oldFrameTime = frame.frameTime
            frame.frameTime = time < frame.animationTime ? frame.animationTime : frame.oldFrameTime &+ range.frameLerp
            var number = range.frameLerp == 0 ? 0 : (frame.frameTime &- frame.animationTime) / range.frameLerp
            if number >= range.frameCount {
                number -= range.frameCount
                if range.loopFrameCount != 0 {
                    number %= range.loopFrameCount
                    number += range.frameCount - range.loopFrameCount
                } else {
                    number = range.frameCount - 1
                    frame.frameTime = time
                }
            }
            frame.frame = range.firstFrame + number
            if time > frame.frameTime { frame.frameTime = time }
        }
        if frame.frameTime > time &+ 200 { frame.frameTime = time }
        if frame.oldFrameTime > time { frame.oldFrameTime = time }
        if frame.frameTime == frame.oldFrameTime {
            frame.backLerp = 0
        } else {
            frame.backLerp = 1 - Float(time &- frame.oldFrameTime) / Float(frame.frameTime &- frame.oldFrameTime)
        }
    }

    /// Runs the timers and animations of the legs and torso (`UI_PlayerAnimation`).
    ///
    /// - Parameter player: The player model.
    /// - Throws: `EngineError.drop(_:)` for a bad animation number.
    mutating func animatePlayer(_ player: inout PlayerModel) throws(EngineError) {
        player.legsAnimationTimer = max(player.legsAnimationTimer &- frameTime, 0)
        sequenceLegs(&player)
        var legs = player.legs
        if legs.isYawing, player.legsAnimation & ~Animation.toggleBit == Animation.legsIdle.rawValue {
            try runLerpFrame(player, &legs, Animation.legsTurn.rawValue)
        } else {
            try runLerpFrame(player, &legs, player.legsAnimation)
        }
        player.legs = legs
        player.torsoAnimationTimer = max(player.torsoAnimationTimer &- frameTime, 0)
        sequenceTorso(&player)
        var torso = player.torso
        try runLerpFrame(player, &torso, player.torsoAnimation)
        player.torso = torso
    }

    /// Turns an angle towards a destination once it is far enough off, faster the farther it is, and keeps it
    /// within a tolerance (`UI_SwingAngles`).
    ///
    /// - Parameters:
    ///   - destination: The angle to turn to, in degrees.
    ///   - swingTolerance: How far off the angle may be before it starts turning.
    ///   - clampTolerance: The farthest off it may be.
    ///   - speed: Degrees a millisecond.
    ///   - angle: The angle.
    ///   - isSwinging: Whether it is turning.
    func swingAngle(
        to destination: Float, swingTolerance: Float, clampTolerance: Float, speed: Float, angle: inout Float,
        isSwinging: inout Bool
    ) {
        if !isSwinging {
            let swing = ClientMath.angleSubtract(angle, destination)
            if swing > swingTolerance || swing < -swingTolerance { isSwinging = true }
        }
        guard isSwinging else { return }
        var swing = ClientMath.angleSubtract(destination, angle)
        var scale = abs(swing)
        if scale < swingTolerance * 0.5 {
            scale = 0.5
        } else if scale < swingTolerance {
            scale = 1
        } else {
            scale = 2
        }
        if swing >= 0 {
            var move = Float(frameTime) * scale * speed
            if move >= swing {
                move = swing
                isSwinging = false
            }
            angle = ClientMath.angleMod(angle + move)
        } else if swing < 0 {
            var move = Float(frameTime) * scale * -speed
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

    /// Returns how far the legs turn from the head for the way the player model walks
    /// (`UI_MovedirAdjustment`).
    ///
    /// - Parameter player: The player model.
    /// - Returns: The turn in degrees: 0, ±22 or ±45.
    static func moveDirectionAdjustment(_ player: PlayerModel) -> Float {
        var move = GameMath.directions(of: player.viewAngles - player.moveAngles).forward
        if abs(move.x) < 0.01 { move.x = 0 }
        if abs(move.y) < 0.01 { move.y = 0 }
        switch (move.y.sign(), move.x.sign()) {
        case (0, 1), (0, -1): return 0
        case (-1, 1), (1, -1): return 22
        case (-1, 0): return 45
        case (-1, -1): return -22
        case (1, 0): return -45
        default: return -22
        }
    }

    /// Turns the legs, torso and head towards where the player model looks and returns their axes
    /// (`UI_PlayerAngles`).
    ///
    /// - Parameter player: The player model.
    /// - Returns: The axes of the legs, of the torso relative to the legs and of the head relative to the torso.
    func playerAxes(_ player: inout PlayerModel) -> (legs: Axis, torso: Axis, head: Axis) {
        var head = player.viewAngles
        head.y = ClientMath.angleMod(head.y)
        var legs = Vector3()
        var torso = Vector3()
        if player.legsAnimation & ~Animation.toggleBit != Animation.legsIdle.rawValue
            || player.torsoAnimation & ~Animation.toggleBit != Animation.torsoStand.rawValue
        {
            player.torso.isYawing = true
            player.torso.isPitching = true
            player.legs.isYawing = true
        }
        let adjust = Self.moveDirectionAdjustment(player)
        legs.y = head.y + adjust
        torso.y = head.y + 0.25 * adjust
        swingAngle(
            to: torso.y, swingTolerance: 25, clampTolerance: 90, speed: Self.swingSpeed,
            angle: &player.torso.yawAngle, isSwinging: &player.torso.isYawing)
        swingAngle(
            to: legs.y, swingTolerance: 40, clampTolerance: 90, speed: Self.swingSpeed,
            angle: &player.legs.yawAngle, isSwinging: &player.legs.isYawing)
        torso.y = player.torso.yawAngle
        legs.y = player.legs.yawAngle
        let destination = head.x > 180 ? (-360 + head.x) * 0.75 : head.x * 0.75
        swingAngle(
            to: destination, swingTolerance: 15, clampTolerance: 30, speed: 0.1, angle: &player.torso.pitchAngle,
            isSwinging: &player.torso.isPitching)
        torso.x = player.torso.pitchAngle
        head = ClientMath.anglesSubtract(head, torso)
        torso = ClientMath.anglesSubtract(torso, legs)
        return (ClientMath.axis(of: legs), ClientMath.axis(of: torso), ClientMath.axis(of: head))
    }

    /// Returns the machine gun barrel's angle, spinning up while attacking and coasting to a stop after
    /// (`UI_MachinegunSpinAngle`).
    ///
    /// - Parameter player: The player model.
    /// - Returns: The angle in degrees.
    func machineGunSpinAngle(_ player: inout PlayerModel) -> Float {
        var delta = playerTime &- player.barrelTime
        let angle: Float
        if player.isBarrelSpinning {
            angle = player.barrelAngle + Float(delta) * Self.spinSpeed
        } else {
            delta = min(delta, Self.coastTime)
            let speed = 0.5 * (Self.spinSpeed + Float(Self.coastTime - delta) / Float(Self.coastTime))
            angle = player.barrelAngle + Float(delta) * speed
        }
        var torso = player.torsoAnimation & ~Animation.toggleBit
        if torso == Animation.torsoAttack2.rawValue { torso = Animation.torsoAttack.rawValue }
        let isAttacking = torso == Animation.torsoAttack.rawValue
        if player.isBarrelSpinning == !isAttacking {
            player.barrelTime = playerTime
            player.barrelAngle = ClientMath.angleMod(angle)
            player.isBarrelSpinning = isAttacking
        }
        return angle
    }
}

extension Float {
    /// The sign of the value as -1, 0 or 1, for matching the cases of `UI_MovedirAdjustment`.
    ///
    /// - Returns: -1 below zero, 1 above, 0 for zero.
    fileprivate func sign() -> Int {
        self < 0 ? -1 : (self > 0 ? 1 : 0)
    }
}
