// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension PlayerMover {
    /// Slows the player by the friction of the ground, water, flight or spectating (`PM_Friction`).
    mutating func applyFriction() {
        var velocity = move.player.velocity
        if isWalking { velocity.z = 0 }  // slopes don't count
        let speed = velocity.length
        if speed < 1 {
            move.player.velocity.x = 0
            move.player.velocity.y = 0  // still sinking in water
            return
        }
        var drop: Float = 0
        if move.waterLevel <= 1 && isWalking && !groundTrace.result.surfaceFlags.contains(.slick)
            && !move.player.flags.contains(.knockback)
        {
            let control = speed < Self.stopSpeed ? Self.stopSpeed : speed
            drop += control * Self.friction * frameTime
        }
        if move.waterLevel != 0 { drop += speed * Self.waterFriction * Float(move.waterLevel) * frameTime }
        if move.player[.flight] != 0 { drop += speed * Self.flightFriction * frameTime }
        if move.player.movementType == MovementType.spectator.rawValue {
            drop += speed * Self.spectatorFriction * frameTime
        }
        var newSpeed = speed - drop
        if newSpeed < 0 { newSpeed = 0 }
        newSpeed /= speed
        move.player.velocity *= newSpeed
    }

    /// Speeds the player up toward `wishSpeed` along `wishDirection`, Quake II's way (`PM_Accelerate`).
    ///
    /// - Parameters:
    ///   - wishDirection: The direction the player wants to go, one unit long.
    ///   - wishSpeed: The speed the player wants, in units a second.
    ///   - acceleration: How fast the speed is gained.
    mutating func accelerate(_ wishDirection: Vector3, _ wishSpeed: Float, by acceleration: Float) {
        let addSpeed = wishSpeed - move.player.velocity.dot(wishDirection)
        if addSpeed <= 0 { return }
        var accelerationSpeed = acceleration * frameTime * wishSpeed
        if accelerationSpeed > addSpeed { accelerationSpeed = addSpeed }
        move.player.velocity += wishDirection * accelerationSpeed
    }

    /// Returns the velocity the command asks for, from the view's directions (the wish of the swimming and flying
    /// moves).
    ///
    /// - Parameter scale: The command's scale, from ``commandScale(_:)``.
    /// - Returns: The velocity, its upward part the command's up move.
    private func wishVelocity(scale: Float) -> Vector3 {
        var wish =
            forward * scale * Float(move.command.forward) + right * scale * Float(move.command.right)
        wish.z += scale * Float(move.command.up)
        return wish
    }

    /// Moves a player leaping out of water, who can't steer but falls (`PM_WaterJumpMove`).
    ///
    /// - Parameter world: The world to move through.
    mutating func waterJumpMove<World: MovementWorld & ~Copyable>(in world: inout World) {
        stepSlide(gravity: true, in: &world)
        move.player.velocity.z -= Float(move.player.gravity) * frameTime
        if move.player.velocity.z < 0 {  // falling again
            move.player.flags.subtract(.timers)
            move.player.movementTime = 0
        }
    }

    /// Moves a swimming player, or makes one leap out onto a ledge (`PM_WaterMove`).
    ///
    /// - Parameter world: The world to move through.
    mutating func waterMove<World: MovementWorld & ~Copyable>(in world: inout World) {
        if checkWaterJump(in: &world) {
            waterJumpMove(in: &world)
            return
        }
        applyFriction()
        let scale = commandScale(move.command)
        var wishDirection = scale == 0 ? Vector3(0, 0, -60) : wishVelocity(scale: scale)  // no move: sink
        var wishSpeed = wishDirection.normalize()
        if wishSpeed > Float(move.player.speed) * Self.swimScale {
            wishSpeed = Float(move.player.speed) * Self.swimScale
        }
        accelerate(wishDirection, wishSpeed, by: Self.waterAccelerate)
        // Up slopes easily under water.
        if hasGroundPlane && move.player.velocity.dot(groundTrace.normal) < 0 {
            let speed = move.player.velocity.length
            move.player.velocity = Self.clip(move.player.velocity, to: groundTrace.normal)
            move.player.velocity.normalize()
            move.player.velocity *= speed
        }
        slide(gravity: false, in: &world)
    }

    /// Moves a flying player or a spectator (`PM_FlyMove`).
    ///
    /// - Parameter world: The world to move through.
    mutating func flyMove<World: MovementWorld & ~Copyable>(in world: inout World) {
        applyFriction()
        let scale = commandScale(move.command)
        var wishDirection = scale == 0 ? Vector3.zero : wishVelocity(scale: scale)
        let wishSpeed = wishDirection.normalize()
        accelerate(wishDirection, wishSpeed, by: Self.flyAccelerate)
        stepSlide(gravity: false, in: &world)
    }

    /// Moves a player in the air, who can steer only a little (`PM_AirMove`).
    ///
    /// - Parameter world: The world to move through.
    mutating func airMove<World: MovementWorld & ~Copyable>(in world: inout World) {
        applyFriction()
        let forwardMove = Float(move.command.forward)
        let rightMove = Float(move.command.right)
        let scale = commandScale(move.command)
        setMovementDirection()
        forward.z = 0
        right.z = 0
        forward.normalize()
        right.normalize()
        var wishDirection = forward * forwardMove + right * rightMove
        wishDirection.z = 0
        var wishSpeed = wishDirection.normalize()
        wishSpeed *= scale
        accelerate(wishDirection, wishSpeed, by: Self.airAccelerate)
        // Ground too steep to stand on still turns the player.
        if hasGroundPlane { move.player.velocity = Self.clip(move.player.velocity, to: groundTrace.normal) }
        stepSlide(gravity: true, in: &world)
    }

    /// Pulls the player toward the grappling hook's point (`PM_GrappleMove`).
    mutating func grappleMove() {
        var velocity = move.player.grapplePoint + forward * -16 - move.player.origin
        let distance = velocity.length
        velocity.normalize()
        velocity *= distance <= 100 ? 10 * distance : 800
        move.player.velocity = velocity
        hasGroundPlane = false
    }

    /// Moves a player on the ground, or starts a swim or a jump (`PM_WalkMove`).
    ///
    /// - Parameter world: The world to move through.
    mutating func walkMove<World: MovementWorld & ~Copyable>(in world: inout World) {
        if move.waterLevel > 2 && forward.dot(groundTrace.normal) > 0 {
            waterMove(in: &world)  // begin swimming
            return
        }
        if checkJump() {
            if move.waterLevel > 1 { waterMove(in: &world) } else { airMove(in: &world) }
            return
        }
        applyFriction()
        let forwardMove = Float(move.command.forward)
        let rightMove = Float(move.command.right)
        let scale = commandScale(move.command)
        setMovementDirection()
        forward.z = 0
        right.z = 0
        // Along the ground's slope.
        forward = Self.clip(forward, to: groundTrace.normal)
        right = Self.clip(right, to: groundTrace.normal)
        forward.normalize()
        right.normalize()
        var wishDirection = forward * forwardMove + right * rightMove
        var wishSpeed = wishDirection.normalize()
        wishSpeed *= scale
        let speed = Float(move.player.speed)
        if move.player.flags.contains(.ducked) && wishSpeed > speed * Self.duckScale {
            wishSpeed = speed * Self.duckScale
        }
        if move.waterLevel != 0 {  // wading, or walking on the bottom
            var waterScale = Float(move.waterLevel) / 3
            waterScale = 1 - (1 - Self.swimScale) * waterScale
            if wishSpeed > speed * waterScale { wishSpeed = speed * waterScale }
        }
        // A player hit, or on ice, has only the control of the air.
        let loosened = groundTrace.result.surfaceFlags.contains(.slick) || move.player.flags.contains(.knockback)
        accelerate(wishDirection, wishSpeed, by: loosened ? Self.airAccelerate : Self.accelerate)
        if loosened { move.player.velocity.z -= Float(move.player.gravity) * frameTime }
        // Along the slope without losing speed.
        let length = move.player.velocity.length
        move.player.velocity = Self.clip(move.player.velocity, to: groundTrace.normal)
        move.player.velocity.normalize()
        move.player.velocity *= length
        if move.player.velocity.x == 0 && move.player.velocity.y == 0 { return }  // standing still
        stepSlide(gravity: false, in: &world)
    }

    /// Slows a dead body on the ground (`PM_DeadMove`).
    mutating func deadMove() {
        guard isWalking else { return }
        let speed = move.player.velocity.length - 20  // extra friction
        if speed <= 0 {
            move.player.velocity = .zero
        } else {
            move.player.velocity.normalize()
            move.player.velocity *= speed
        }
    }

    /// Moves a player through walls, with no gravity (`PM_NoclipMove`).
    mutating func noClipMove() {
        move.player.viewHeight = GameRules.standingViewHeight
        let speed = move.player.velocity.length
        if speed < 1 {
            move.player.velocity = .zero
        } else {
            let control = speed < Self.stopSpeed ? Self.stopSpeed : speed
            var newSpeed = speed - control * (Self.friction * 1.5) * frameTime
            if newSpeed < 0 { newSpeed = 0 }
            newSpeed /= speed
            move.player.velocity *= newSpeed
        }
        let scale = commandScale(move.command)
        var wishDirection = forward * Float(move.command.forward) + right * Float(move.command.right)
        wishDirection.z += Float(move.command.up)
        var wishSpeed = wishDirection.normalize()
        wishSpeed *= scale
        accelerate(wishDirection, wishSpeed, by: Self.accelerate)
        move.player.origin += move.player.velocity * frameTime
    }
}
