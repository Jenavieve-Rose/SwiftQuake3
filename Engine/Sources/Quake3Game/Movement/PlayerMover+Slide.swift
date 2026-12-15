// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension PlayerMover {
    /// The most planes one slide turns along before it stops the player (`MAX_CLIP_PLANES`, `bg_slidemove.c`).
    static let maximumClipPlanes = 5

    /// Moves the player along its velocity for the step, sliding along up to four surfaces it hits
    /// (`PM_SlideMove`, `bg_slidemove.c`).
    ///
    /// With `gravity` the velocity is half-way through the step's fall while moving and the full fall after it.
    /// A slide that meets three planes at once stops the player dead.
    ///
    /// - Parameters:
    ///   - gravity: Whether the player falls during the move.
    ///   - world: The world to move through.
    /// - Returns: `true` if the player hit something; otherwise, `false`.
    @discardableResult
    mutating func slide<World: MovementWorld & ~Copyable>(gravity: Bool, in world: inout World) -> Bool {
        var (primalVelocity, endVelocity, planes) = startSliding(gravity: gravity)
        var timeLeft = frameTime

        // id's `for` loop: `continue` counts a bump, `break` doesn't.
        var bumps = 0
        while bumps < 4 {
            let end = move.player.origin + move.player.velocity * timeLeft
            let trace = world.trace(
                from: move.player.origin, to: end, box: move.box, skipping: move.player.clientNumber,
                mask: move.traceMask)
            if trace.result.isAllSolid {
                move.player.velocity.z = 0  // trapped: no falling damage builds up
                return true
            }
            if trace.result.fraction > 0 { move.player.origin = trace.result.endPosition }
            if trace.result.fraction == 1 { break }
            addTouch(trace.entityNumber)
            timeLeft -= timeLeft * trace.result.fraction
            if planes.count >= Self.maximumClipPlanes {
                move.player.velocity = .zero
                return true
            }
            // The same plane again: nudge out along it, which fixes epsilon trouble on planes off the axes.
            if planes.contains(where: { trace.normal.dot($0) > 0.99 }) {
                move.player.velocity = trace.normal + move.player.velocity
                bumps += 1
                continue
            }
            planes.append(trace.normal)
            if turnAlong(planes, endVelocity: &endVelocity) == true { return true }
            bumps += 1
        }
        if gravity { move.player.velocity = endVelocity }
        if move.player.movementTime != 0 { move.player.velocity = primalVelocity }  // a timer keeps the velocity
        return bumps != 0
    }

    /// Sets up a slide: with `gravity`, the velocity half-way through the step's fall, then the planes the slide
    /// starts with (the start of `PM_SlideMove`).
    ///
    /// - Parameter gravity: Whether the player falls during the move.
    /// - Returns: The velocity to keep when a timer runs, the velocity after the fall (zero without `gravity`),
    ///   and the first planes: the ground's, if the player stands on one, then the direction of the move.
    private mutating func startSliding(
        gravity: Bool
    ) -> (primalVelocity: Vector3, endVelocity: Vector3, planes: [Vector3]) {
        var primalVelocity = move.player.velocity
        var endVelocity = Vector3.zero
        if gravity {
            endVelocity = move.player.velocity
            endVelocity.z -= Float(move.player.gravity) * frameTime
            move.player.velocity.z = (move.player.velocity.z + endVelocity.z) * 0.5
            primalVelocity.z = endVelocity.z
            if hasGroundPlane { move.player.velocity = Self.clip(move.player.velocity, to: groundTrace.normal) }
        }
        var planes: [Vector3] = []
        if hasGroundPlane { planes.append(groundTrace.normal) }
        var heading = move.player.velocity
        heading.normalize()
        planes.append(heading)
        return (primalVelocity, endVelocity, planes)
    }

    /// Turns the velocity, and the velocity after the fall, along the first plane the move goes into, and along
    /// the crease with a second (the inner loops of `PM_SlideMove`).
    ///
    /// - Parameters:
    ///   - planes: The planes hit so far, the ground and the first direction among them.
    ///   - endVelocity: The velocity after the step's fall, turned the same way.
    /// - Returns: `true` if a third plane stopped the player, `false` if the velocity was turned, or `nil` if
    ///   the move goes into no plane.
    private mutating func turnAlong(_ planes: [Vector3], endVelocity: inout Vector3) -> Bool? {
        for (first, plane) in planes.enumerated() {
            let into = move.player.velocity.dot(plane)
            if into >= 0.1 { continue }  // the move doesn't go into this plane
            if -into > impactSpeed { impactSpeed = -into }
            var clipVelocity = Self.clip(move.player.velocity, to: plane)
            var endClipVelocity = Self.clip(endVelocity, to: plane)
            for (second, other) in planes.enumerated() where second != first {
                if clipVelocity.dot(other) >= 0.1 { continue }
                clipVelocity = Self.clip(clipVelocity, to: other)
                endClipVelocity = Self.clip(endClipVelocity, to: other)
                if clipVelocity.dot(plane) >= 0 { continue }  // it doesn't go back into the first plane
                var crease = plane.cross(other)
                crease.normalize()
                clipVelocity = crease * crease.dot(move.player.velocity)
                crease = plane.cross(other)
                crease.normalize()
                endClipVelocity = crease * crease.dot(endVelocity)
                for (third, last) in planes.enumerated() where third != first && third != second {
                    if clipVelocity.dot(last) >= 0.1 { continue }
                    move.player.velocity = .zero  // stopped dead where three planes meet
                    return true
                }
            }
            move.player.velocity = clipVelocity
            endVelocity = endClipVelocity
            return false
        }
        return nil
    }

    /// Moves the player as ``slide(gravity:in:)`` does, and if something was in the way, tries the move again
    /// from a step higher and keeps it, pressed back down (`PM_StepSlideMove`, `bg_slidemove.c`).
    ///
    /// - Parameters:
    ///   - gravity: Whether the player falls during the move.
    ///   - world: The world to move through.
    mutating func stepSlide<World: MovementWorld & ~Copyable>(gravity: Bool, in world: inout World) {
        let startOrigin = move.player.origin
        let startVelocity = move.player.velocity
        if !slide(gravity: gravity, in: &world) { return }  // it got all the way the first time

        var down = startOrigin
        down.z -= GameRules.stepHeight
        var trace = world.trace(
            from: startOrigin, to: down, box: move.box, skipping: move.player.clientNumber, mask: move.traceMask)
        // Never step up while still going up.
        if move.player.velocity.z > 0 && (trace.result.fraction == 1 || trace.normal.dot(Vector3(0, 0, 1)) < 0.7) {
            return
        }
        var up = startOrigin
        up.z += GameRules.stepHeight
        trace = world.trace(
            from: startOrigin, to: up, box: move.box, skipping: move.player.clientNumber, mask: move.traceMask)
        if trace.result.isAllSolid { return }  // no room to step up

        let stepSize = trace.result.endPosition.z - startOrigin.z
        move.player.origin = trace.result.endPosition
        move.player.velocity = startVelocity
        slide(gravity: gravity, in: &world)

        down = move.player.origin
        down.z -= stepSize
        trace = world.trace(
            from: move.player.origin, to: down, box: move.box, skipping: move.player.clientNumber,
            mask: move.traceMask)
        if !trace.result.isAllSolid { move.player.origin = trace.result.endPosition }
        if trace.result.fraction < 1 { move.player.velocity = Self.clip(move.player.velocity, to: trace.normal) }

        let delta = move.player.origin.z - startOrigin.z
        if delta > 2 {
            addEvent(delta < 7 ? .stepUp4 : delta < 11 ? .stepUp8 : delta < 15 ? .stepUp12 : .stepUp16)
        }
    }
}
