// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_move.c (`AAS_ClientMovementPrediction`)

import Quake3Foundation

extension AASMovementPredictor {
    /// Returns the result when the trace of this frame passes through an area an area event names; otherwise, `nil`.
    ///
    /// The areas the trace crosses, 20 at most, are tested in order for the named area, a jump pad (not in the
    /// first frame), a teleporter and a cluster portal; the result is at the point where the trace entered the area.
    ///
    /// - Parameters:
    ///   - stopEvents: The events to stop at.
    ///   - stopArea: The area ``AASStopEvents/enterArea`` means.
    /// - Returns: The result, or `nil` when no area event happens.
    func areaEvent(_ stopEvents: AASStopEvents, stopArea: Int32) -> AASClientMove? {
        let events: AASStopEvents = [.enterArea, .touchJumpPad, .touchTeleporter, .touchClusterPortal]
        guard !stopEvents.isDisjoint(with: events) else { return nil }
        let areas = world.traceAreas(from: position, to: trace.endPosition, maximum: 20, engine: engine)
        for (area, point) in areas {
            let contents = world.file.areaSettings[Int(area)].contents
            let event: AASStopEvents? =
                if stopEvents.contains(.enterArea), area == stopArea {
                    .enterArea
                } else if stopEvents.contains(.touchJumpPad), frame != 0, contents.contains(.jumpPad) {
                    .touchJumpPad
                } else if stopEvents.contains(.touchTeleporter), contents.contains(.teleporter) {
                    .touchTeleporter
                } else if stopEvents.contains(.touchClusterPortal), contents.contains(.clusterPortal) {
                    .touchClusterPortal
                } else {
                    nil
                }
            if let event { return scaled(stopped(at: point, area: area, event: event, keepsTrace: true)) }
        }
        return nil
    }

    /// Returns the result when this frame's trace touches the box of ``AASStopEvents/hitBoundingBox``; otherwise,
    /// `nil`.
    ///
    /// As in id's code, a trace that misses the box is still marked as having gone all the way
    /// (``AASWorld/clipToBox(_:from:to:presence:mins:maxs:engine:)``).
    ///
    /// - Parameter box: The box, in world coordinates.
    /// - Returns: The result, or `nil` when the trace misses the box.
    mutating func boxEvent(_ box: (mins: Vector3, maxs: Vector3)) -> AASClientMove? {
        let end = trace.endPosition
        guard
            world.clipToBox(
                &trace, from: position, to: end, presence: presence, mins: box.mins, maxs: box.maxs, engine: engine)
        else { return nil }
        let point = trace.endPosition
        return scaled(stopped(at: point, area: area(at: point), event: .hitBoundingBox, keepsTrace: true))
    }

    /// Handles a trace of this frame that hit a plane: a landing in the named area, a step up, or a slide along the
    /// plane, with a hard landing's event; gives the result when one of those stops the prediction.
    ///
    /// A vertical plane, when the player hasn't jumped in the last two frames, is tested for a step: a box dropped
    /// from ``AASSettings/maximumStep`` above, a quarter unit back from the plane, that lands on a floor the player
    /// can stand on. Otherwise what is left of the movement and the frame's velocity lose their parts into the plane,
    /// with id's `VectorMA` macro, which computes the dot product again after each component changes.
    ///
    /// - Parameters:
    ///   - end: Where this trace was aimed.
    ///   - stopEvents: The events to stop at.
    ///   - stopArea: The area ``AASStopEvents/hitGroundArea`` means.
    /// - Returns: The result, or `nil` when the prediction goes on.
    mutating func collide(end: Vector3, stopEvents: AASStopEvents, stopArea: Int32) -> AASClientMove? {
        let settings = world.settings
        let normal = world.file.planes[Int(trace.plane)].normal
        if stopEvents.contains(.hitGroundArea), normal.dot(AASWorld.up) > settings.maximumSteepness {
            var start = position
            start.z = Float(Double(start.z) + 0.5)
            if area(at: start) == stopArea {
                return scaled(stopped(at: start, area: stopArea, event: .hitGroundArea, keepsTrace: true))
            }
        }
        if normal.z == 0, jumpFrame < 0 || frame - jumpFrame > 2, stepUp(end: end, normal: normal) { return nil }
        leftVelocity = Self.slide(leftVelocity, along: normal)
        let old = frameVelocity
        frameVelocity = Self.slide(frameVelocity, along: normal)
        if normal.dot(AASWorld.up) > settings.maximumSteepness { isOnGround = true }
        guard stopEvents.contains(.hitGroundDamage) else { return nil }
        var delta: Float = 0
        if old.z < 0, frameVelocity.z > old.z, !isOnGround {
            delta = old.z
        } else if isOnGround {
            delta = frameVelocity.z - old.z
        }
        guard delta != 0 else { return nil }
        delta = delta * 10
        delta = Float(Double(delta * delta) * 0.0001)
        if isSwimming { delta = 0 }
        guard delta > 40 else { return nil }
        // id's code keeps the velocity of a frame here, not of a second.
        var move = stopped(at: position, area: area(at: position), event: .hitGroundDamage, keepsTrace: true)
        move.velocity = frameVelocity
        return move
    }

    /// Steps the player up onto a step in front of a vertical plane, if there is one, and gives whether it did.
    ///
    /// - Parameters:
    ///   - end: Where this trace was aimed.
    ///   - normal: The vertical plane's normal.
    /// - Returns: Whether the player stepped up.
    private mutating func stepUp(end: Vector3, normal: Vector3) -> Bool {
        let settings = world.settings
        var start = Vector3(
            AASWorld.doubleSum(position.x, normal.x, -0.25), AASWorld.doubleSum(position.y, normal.y, -0.25),
            AASWorld.doubleSum(position.z, normal.z, -0.25))
        let stepEnd = start
        start.z += settings.maximumStep
        let step = world.traceClientBox(
            from: start, to: stepEnd, presence: presence, passEntity: entity, engine: engine)
        guard !step.startsInSolid,
            world.file.planes[Int(step.plane)].normal.dot(AASWorld.up) > settings.maximumSteepness
        else { return false }
        leftVelocity = end - step.endPosition
        leftVelocity.z = 0
        frameVelocity.z = 0
        position.z = step.endPosition.z
        return true
    }

    /// Returns the result when the player, going down, has lava, slime or water at its feet that it should stop at;
    /// otherwise, `nil`.
    ///
    /// The world's contents 22 units below the origin and the contents of the area the origin is in both count. The
    /// result keeps every liquid asked for, the contents at the feet, and no trace.
    ///
    /// - Parameter stopEvents: The events to stop at.
    /// - Returns: The result, or `nil` when the prediction goes on.
    func liquidEvent(_ stopEvents: AASStopEvents) -> AASClientMove? {
        var feet = position
        feet.z -= 22
        let contents = engine.pointContents(at: feet)
        var event: AASStopEvents = []
        if contents & 8 != 0 { event.insert(.enterLava) }
        if contents & 16 != 0 { event.insert(.enterSlime) }
        if contents & 32 != 0 { event.insert(.enterWater) }
        let area = area(at: position)
        let areaContents = world.file.areaSettings[Int(area)].contents
        if areaContents.contains(.lava) { event.insert(.enterLava) }
        if areaContents.contains(.slime) { event.insert(.enterSlime) }
        if areaContents.contains(.water) { event.insert(.enterWater) }
        guard !event.isDisjoint(with: stopEvents) else { return nil }
        var move = scaled(stopped(at: position, area: area, event: event.intersection(stopEvents), keepsTrace: false))
        move.endContents = contents
        return move
    }

    /// Finds whether the player is on the ground now, and gives the result when that, or leaving the ground, or a
    /// gap ahead stops the prediction; otherwise, `nil`.
    ///
    /// A gap is a crouching box that falls more than a step and a unit when dropped
    /// 48 + ``AASSettings/maximumBarrier`` units, to a point not in water; the result is then where the frame started.
    ///
    /// - Parameter stopEvents: The events to stop at.
    /// - Returns: The result, or `nil` when the prediction goes on.
    mutating func groundEvent(_ stopEvents: AASStopEvents) -> AASClientMove? {
        let settings = world.settings
        isOnGround = world.isOnGround(position, presence: presence, passEntity: entity, engine: engine)
        if isOnGround {
            guard stopEvents.contains(.hitGround) else { return nil }
            return scaled(stopped(at: position, area: area(at: position), event: .hitGround, keepsTrace: true))
        }
        if stopEvents.contains(.leaveGround) {
            return scaled(stopped(at: position, area: area(at: position), event: .leaveGround, keepsTrace: true))
        }
        guard stopEvents.contains(.gap) else { return nil }
        var end = position
        end.z -= 48 + settings.maximumBarrier
        let gap = world.traceClientBox(from: position, to: end, presence: .crouch, passEntity: -1, engine: engine)
        guard !gap.startsInSolid, gap.endPosition.z < position.z - settings.maximumStep - 1,
            engine.pointContents(at: end) & 32 == 0
        else { return nil }
        return scaled(stopped(at: lastPosition, area: area(at: lastPosition), event: .gap, keepsTrace: true))
    }

    /// Returns a result at a point after this many frames, with the player's presence, and the last trace if asked.
    ///
    /// The velocity is left zero for the caller to fill.
    ///
    /// - Parameters:
    ///   - point: Where the player ends.
    ///   - area: The area there.
    ///   - event: What stopped the prediction.
    ///   - keepsTrace: Whether id's code copies the last trace into the result here.
    /// - Returns: The result.
    func stopped(at point: Vector3, area: Int32, event: AASStopEvents, keepsTrace: Bool) -> AASClientMove {
        var move = AASClientMove()
        move.endPosition = point
        move.endArea = area
        if keepsTrace { move.trace = trace }
        move.stopEvent = event
        move.presence = presence
        move.time = Float(frame) * frameTime
        move.frames = frame
        return move
    }

    /// Returns a result with the frame's velocity in units a second.
    ///
    /// - Parameter move: The result.
    /// - Returns: The result with its velocity.
    private func scaled(_ move: AASClientMove) -> AASClientMove {
        var move = move
        move.velocity = frameVelocity * (1 / frameTime)
        return move
    }

    /// Returns the number of the area a point is in.
    ///
    /// - Parameter point: The point.
    /// - Returns: The area, or 0 in solid.
    func area(at point: Vector3) -> Int32 { world.areaNumber(at: point, engine: engine) }

    /// Returns a vector without its part into a plane, as id's `VectorMA(v, -DotProduct(v, n), n, v)` gives it.
    ///
    /// The macro writes each component before the next is computed, and computes the dot product again for each,
    /// so the second and third use the components already changed.
    ///
    /// - Parameters:
    ///   - vector: The vector.
    ///   - normal: The plane's normal.
    /// - Returns: The vector along the plane.
    static func slide(_ vector: Vector3, along normal: Vector3) -> Vector3 {
        var result = vector
        result.x = result.x + normal.x * -result.dot(normal)
        result.y = result.y + normal.y * -result.dot(normal)
        result.z = result.z + normal.z * -result.dot(normal)
        return result
    }
}
