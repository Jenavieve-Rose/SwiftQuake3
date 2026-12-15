// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension PlayerMover {
    /// Starts a jump if the command asks for one and the player may (`PM_CheckJump`).
    ///
    /// - Returns: `true` if the player jumped; otherwise, `false`.
    mutating func checkJump() -> Bool {
        if move.player.flags.contains(.respawned) { return false }  // not until every button is up
        if move.command.up < 10 { return false }
        if move.player.flags.contains(.jumpHeld) {
            move.command.up = 0  // so that the scale doesn't slow running
            return false
        }
        hasGroundPlane = false
        isWalking = false
        move.player.flags.insert(.jumpHeld)
        move.player.groundEntity = GameRules.noEntity
        move.player.velocity.z = GameRules.jumpSpeed
        addEvent(.jump)
        startJumpAnimation()
        return true
    }

    /// Forces the jump animation, backwards when the player is backing away.
    private mutating func startJumpAnimation() {
        if move.command.forward >= 0 {
            forceLegs(.legsJump)
            move.player.flags.remove(.backwardsJump)
        } else {
            forceLegs(.legsJumpBackwards)
            move.player.flags.insert(.backwardsJump)
        }
    }

    /// Starts a leap out of water when the player swims at a ledge with room above it (`PM_CheckWaterJump`).
    ///
    /// - Parameter world: The world to look in.
    /// - Returns: `true` if the player leapt; otherwise, `false`.
    mutating func checkWaterJump<World: MovementWorld & ~Copyable>(in world: inout World) -> Bool {
        if move.player.movementTime != 0 || move.waterLevel != 2 { return false }
        var flatForward = Vector3(forward.x, forward.y, 0)
        flatForward.normalize()
        var spot = move.player.origin + flatForward * 30
        spot.z += 4
        if !world.contents(at: spot, skipping: move.player.clientNumber).contains(.solid) { return false }
        spot.z += 16
        if !world.contents(at: spot, skipping: move.player.clientNumber).isEmpty { return false }
        move.player.velocity = forward * 200
        move.player.velocity.z = 350
        move.player.flags.insert(.waterJump)
        move.player.movementTime = 2000
        return true
    }

    /// Plays the landing, and the sound of a fall by how fast the player hit the ground (`PM_CrashLand`).
    mutating func crashLand() {
        forceLegs(move.player.flags.contains(.backwardsJump) ? .legsLandBackwards : .legsLand)
        move.player.legsTimer = GameRules.landingTime
        // The exact speed at landing, from the fall over the step.
        let distance = move.player.origin.z - previousOrigin.z
        let speed = previousVelocity.z
        let acceleration = -Float(move.player.gravity)
        let a = acceleration / 2
        let b = speed
        let c = -distance
        let discriminant = b * b - 4 * a * c
        if discriminant < 0 { return }
        let time = (-b - discriminant.squareRoot()) / (2 * a)
        var delta = speed + time * acceleration
        delta = delta * delta * 0.0001
        if move.player.flags.contains(.ducked) { delta *= 2 }
        if move.waterLevel == 3 { return }  // no falling damage under water
        if move.waterLevel == 2 { delta *= 0.25 }
        if move.waterLevel == 1 { delta *= 0.5 }
        if delta < 1 { return }
        // Bounce pads have no damage and no crunch.
        if !groundTrace.result.surfaceFlags.contains(.noDamage) {
            if delta > 60 {
                addEvent(.farFall)
            } else if delta > 40 {
                if move.player[.health] > 0 { addEvent(.mediumFall) }  // a grunt of pain
            } else if delta > 7 {
                addEvent(.shortFall)
            } else {
                addEvent(footstepForSurface())
            }
        }
        move.player.bobCycle = 0
    }

    /// Returns the footstep for the ground's surface, or ``EntityEvent/none`` (`PM_FootstepForSurface`).
    ///
    /// - Returns: The event.
    func footstepForSurface() -> EntityEvent {
        let flags = groundTrace.result.surfaceFlags
        return flags.contains(.noSteps) ? .none : flags.contains(.metalSteps) ? .metalFootstep : .footstep
    }

    /// Looks for room within one unit of a player stuck in solid, and takes the ground trace from there
    /// (`PM_CorrectAllSolid`).
    ///
    /// - Parameters:
    ///   - trace: The trace, changed to the last one taken.
    ///   - world: The world to look in.
    /// - Returns: `true` if there was room; otherwise, `false`, with the player in the air.
    mutating func correctAllSolid<World: MovementWorld & ~Copyable>(
        _ trace: inout GameTrace, in world: inout World
    ) -> Bool {
        for i in -1...1 {
            for j in -1...1 {
                for k in -1...1 {
                    let point = move.player.origin + Vector3(Float(i), Float(j), Float(k))
                    trace = world.trace(
                        from: point, to: point, box: move.box, skipping: move.player.clientNumber,
                        mask: move.traceMask)
                    if !trace.result.isAllSolid {
                        var below = move.player.origin
                        below.z -= 0.25
                        trace = world.trace(
                            from: move.player.origin, to: below, box: move.box,
                            skipping: move.player.clientNumber, mask: move.traceMask)
                        groundTrace = trace
                        return true
                    }
                }
            }
        }
        move.player.groundEntity = GameRules.noEntity
        hasGroundPlane = false
        isWalking = false
        return false
    }

    /// Puts the player in the air, with the jump animation if the ground is far below (`PM_GroundTraceMissed`).
    ///
    /// - Parameter world: The world to look in.
    mutating func missGround<World: MovementWorld & ~Copyable>(in world: inout World) {
        if move.player.groundEntity != GameRules.noEntity {
            // Only just falling: jump if the ground is far, so stairs don't make a backflip.
            var point = move.player.origin
            point.z -= 64
            let trace = world.trace(
                from: move.player.origin, to: point, box: move.box, skipping: move.player.clientNumber,
                mask: move.traceMask)
            if trace.result.fraction == 1 { startJumpAnimation() }
        }
        move.player.groundEntity = GameRules.noEntity
        hasGroundPlane = false
        isWalking = false
    }

    /// Finds the ground a quarter of a unit below the player, and lands or leaves it (`PM_GroundTrace`).
    ///
    /// - Parameter world: The world to look in.
    mutating func traceGround<World: MovementWorld & ~Copyable>(in world: inout World) {
        var point = move.player.origin
        point.z -= 0.25
        var trace = world.trace(
            from: move.player.origin, to: point, box: move.box, skipping: move.player.clientNumber,
            mask: move.traceMask)
        groundTrace = trace
        if trace.result.isAllSolid && !correctAllSolid(&trace, in: &world) { return }
        if trace.result.fraction == 1 {
            missGround(in: &world)  // free fall
            return
        }
        // Thrown off the ground.
        if move.player.velocity.z > 0 && move.player.velocity.dot(trace.normal) > 10 {
            startJumpAnimation()
            move.player.groundEntity = GameRules.noEntity
            hasGroundPlane = false
            isWalking = false
            return
        }
        // Too steep to stand on.
        if trace.normal.z < GameRules.walkableSlope {
            move.player.groundEntity = GameRules.noEntity
            hasGroundPlane = true
            isWalking = false
            return
        }
        hasGroundPlane = true
        isWalking = true
        if move.player.flags.contains(.waterJump) {  // solid ground ends a leap out of water
            move.player.flags.subtract([.waterJump, .landing])
            move.player.movementTime = 0
        }
        if move.player.groundEntity == GameRules.noEntity {
            crashLand()
            // A hard landing, not a walk down a slope, holds off the next jump.
            if previousVelocity.z < -200 {
                move.player.flags.insert(.landing)
                move.player.movementTime = 250
            }
        }
        move.player.groundEntity = trace.entityNumber
        addTouch(trace.entityNumber)
    }

    /// Finds how deep in liquid the player is, from the feet, the waist and the eyes (`PM_SetWaterLevel`).
    ///
    /// - Parameter world: The world to look in.
    mutating func setWaterLevel<World: MovementWorld & ~Copyable>(in world: inout World) {
        move.waterLevel = 0
        move.waterType = []
        var point = move.player.origin
        point.z = move.player.origin.z + Float(GameRules.boxBottom) + 1
        var contents = world.contents(at: point, skipping: move.player.clientNumber)
        guard !contents.isDisjoint(with: .liquid) else { return }
        let eyes = move.player.viewHeight &- GameRules.boxBottom
        let waist = eyes / 2
        move.waterType = contents
        move.waterLevel = 1
        point.z = move.player.origin.z + Float(GameRules.boxBottom) + Float(waist)
        contents = world.contents(at: point, skipping: move.player.clientNumber)
        guard !contents.isDisjoint(with: .liquid) else { return }
        move.waterLevel = 2
        point.z = move.player.origin.z + Float(GameRules.boxBottom) + Float(eyes)
        contents = world.contents(at: point, skipping: move.player.clientNumber)
        if !contents.isDisjoint(with: .liquid) { move.waterLevel = 3 }
    }

    /// Sets the player's box and eye height, crouching or standing up where there is room (`PM_CheckDuck`).
    ///
    /// - Parameter world: The world to look in.
    mutating func checkDuck<World: MovementWorld & ~Copyable>(in world: inout World) {
        if move.player[.invulnerability] != 0 {
            move.box =
                move.player.flags.contains(.invulnerabilityExpanded)
                ? Bounds(minimum: Vector3(-42, -42, -42), maximum: Vector3(42, 42, 42))  // the sphere
                : Bounds(minimum: Vector3(-15, -15, Float(GameRules.boxBottom)), maximum: Vector3(15, 15, 16))
            move.player.flags.insert(.ducked)
            move.player.viewHeight = GameRules.crouchingViewHeight
            return
        }
        move.player.flags.remove(.invulnerabilityExpanded)
        move.box.minimum = Vector3(-15, -15, Float(GameRules.boxBottom))
        move.box.maximum.x = 15
        move.box.maximum.y = 15
        if move.player.movementType == MovementType.dead.rawValue {
            move.box.maximum.z = -8
            move.player.viewHeight = GameRules.deadViewHeight
            return
        }
        if move.command.up < 0 {
            move.player.flags.insert(.ducked)
        } else if move.player.flags.contains(.ducked) {
            move.box.maximum.z = 32  // try to stand up
            let trace = world.trace(
                from: move.player.origin, to: move.player.origin, box: move.box,
                skipping: move.player.clientNumber, mask: move.traceMask)
            if !trace.result.isAllSolid { move.player.flags.remove(.ducked) }
        }
        let ducked = move.player.flags.contains(.ducked)
        move.box.maximum.z = ducked ? 16 : 32
        move.player.viewHeight = ducked ? GameRules.crouchingViewHeight : GameRules.standingViewHeight
    }
}
