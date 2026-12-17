// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Jump`)

import Quake3Foundation

extension AASWorld {
    /// The contents a jump may not land in: lava and slime (`CONTENTS_LAVA`, `CONTENTS_SLIME`).
    static let harmfulContents: Int32 = 8 | 16

    /// Makes a jump or a walk off a ledge across a gap between the floors of two grounded areas
    /// (`AAS_Reachability_Jump`).
    ///
    /// The nearest points of the floors' edges (``AASClosestEdgePoints``) must be more than 4 units and less than
    /// twice the longest jump apart. Within 48 units and 8 units of height the bot walks off at 400 units a second;
    /// one that can fall across walks off at 1.2 times the speed needed; otherwise it jumps at 1.05 times the speed
    /// needed, at least 10 units across. Floor a player could stand on, without lava or slime, within a barrier jump
    /// below either end means there is no gap. Then movement is predicted towards the end and a little to each side,
    /// and one prediction must finish in 30 frames, enter no lava, slime or cluster portal (unless one of the areas
    /// is a portal), and pass through the second area in its last 64 units.
    ///
    /// id's function returned `false` even when it made a reachability; so does the port.
    ///
    /// - Parameters:
    ///   - area: The area the reachability starts in.
    ///   - other: The area it leads to.
    ///   - engine: Where a full heap is reported, and what the movement is predicted and traced through.
    /// - Returns: `false`.
    mutating func makeJumpReachability(from area: Int32, to other: Int32, engine: some BotLibraryImport) -> Bool {
        guard isGroundedArea(area), isGroundedArea(other), !isCrouchArea(area), !isCrouchArea(other) else {
            return false
        }
        let jumpVelocity = settings.jumpVelocity
        let longest = 2 * maximumJumpDistance(jumpVelocity)
        guard areBoxesNear(area, other, margin: longest, axes: 2),
            file.areas[Int(other)].mins.z <= file.areas[Int(area)].maxs.z + maximumJumpHeight(jumpVelocity)
        else { return false }
        let closest = closestFloorPoints(area, other)
        let start = (closest.start1 + closest.start2) * 0.5
        let end = (closest.end1 + closest.end2) * 0.5
        guard closest.distance > 4, closest.distance < longest else { return false }
        var speed: Float
        var type: AASTravel
        if closest.distance <= 48, abs(start.z - end.z) < 8 {
            (speed, type) = (400, .walkOffLedge)
        } else if case let fall = horizontalVelocityForJump(0, from: start, to: end), fall.isPossible {
            (speed, type) = (fall.velocity * 1.2, .walkOffLedge)
        } else {
            let jump = horizontalVelocityForJump(jumpVelocity, from: start, to: end)
            guard jump.isPossible else { return false }
            (speed, type) = (jump.velocity * 1.05, .jump)
            var across = end - start
            across.z = 0
            if across.length < 10 { return false }
        }
        var direction = end - start
        direction.normalize()
        guard !hasFloorBelow(start + direction, engine: engine), !hasFloorBelow(end + direction * -1, engine: engine)
        else { return false }
        guard predictsJump(from: area, to: other, start: start, end: end, speed: speed, type: type, engine: engine)
        else { return false }
        var across = end - start
        let height = across.z
        across.z = 0
        var reachability = AASReachability(
            area: other, face: 0, edge: 0, start: start, end: end, travelType: type.rawValue, travelTime: 0)
        if type == .walkOffLedge, height > across.length {
            reachability.travelTime = Self.travelTime(
                settings.startWalkOffLedgeTime + height * 50 / settings.gravity)
        } else {
            reachability.travelTime = Self.travelTime(
                settings.startJumpTime + (start - end).length * 240 / settings.maximumWalkVelocity)
        }
        if !isJumpPadArea(other) {
            if fallDelta(start.z - end.z) > settings.fallDelta5 {
                reachability.travelTime = Self.travelTime(Float(reachability.travelTime) + settings.fallDamage5Time)
            } else if fallDelta(start.z - end.z) > settings.fallDelta10 {
                reachability.travelTime = Self.travelTime(Float(reachability.travelTime) + settings.fallDamage10Time)
            }
        }
        addReachability(reachability, from: area, engine: engine)
        return false
    }

    /// Returns the nearest points between the edges of two areas' ground faces.
    ///
    /// - Parameters:
    ///   - area: The first area.
    ///   - other: The second area.
    /// - Returns: The points, with a distance of 999,999 when either has no ground face.
    private func closestFloorPoints(_ area: Int32, _ other: Int32) -> AASClosestEdgePoints {
        var closest = AASClosestEdgePoints()
        let grounds = signedFaces(ofArea: other).map { file.faces[Int(abs($0))] }.filter { $0.flags.contains(.ground) }
        for signed in signedFaces(ofArea: area) {
            let face = file.faces[Int(abs(signed))]
            guard face.flags.contains(.ground) else { continue }
            for ground in grounds {
                for first in signedEdges(ofFace: face) {
                    let edge1 = file.edges[Int(abs(first))]
                    for second in signedEdges(ofFace: ground) {
                        let edge2 = file.edges[Int(abs(second))]
                        closest.consider(
                            file.vertexes[Int(edge1.start)], file.vertexes[Int(edge1.end)],
                            file.vertexes[Int(edge2.start)], file.vertexes[Int(edge2.end)],
                            plane1: file.planes[Int(face.plane)], plane2: file.planes[Int(ground.plane)])
                    }
                }
            }
        }
        return closest
    }

    /// Returns `true` if a standing player dropped 100 units from a point lands, within a barrier jump, on floor
    /// it could stand on that has no lava or slime, or starts in solid; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - engine: What gives the contents where the player lands.
    /// - Returns: Whether there is no gap below the point to jump over.
    private func hasFloorBelow(_ point: Vector3, engine: some BotLibraryImport) -> Bool {
        var bottom = point
        bottom.z -= 100
        let trace = traceClientBox(from: point, to: bottom, presence: .normal, passEntity: -1, engine: engine)
        if trace.startsInSolid { return true }
        guard trace.fraction < 1,
            Double(file.planes[Int(trace.plane)].normal.dot(Self.up)) >= 0.7,
            engine.pointContents(at: trace.endPosition) & Self.harmfulContents == 0
        else { return false }
        return point.z - trace.endPosition.z <= settings.maximumBarrier
    }

    /// Returns `true` if a predicted jump or fall from `start` towards `end`, or a little to either side, ends in
    /// `other`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - area: The area the jump starts in.
    ///   - other: The area it should reach.
    ///   - start: The take-off point.
    ///   - end: The landing point.
    ///   - speed: The speed across, in units a second.
    ///   - type: ``AASTravel/jump`` to jump, otherwise to walk off.
    ///   - engine: What the movement is predicted and traced through.
    /// - Returns: Whether one of the three predictions lands in `other`.
    private func predictsJump(
        from area: Int32, to other: Int32, start: Vector3, end: Vector3, speed: Float, type: AASTravel,
        engine: some BotLibraryImport
    ) -> Bool {
        let command = Vector3(0, 0, type == .jump ? settings.jumpVelocity : 0)
        var forward = end - start
        forward.z = 0
        forward.normalize()
        let sidewards = forward.cross(Self.up)
        var stops: AASStopEvents = [.hitGround, .enterWater, .enterSlime, .enterLava, .hitGroundDamage]
        if !isClusterPortalArea(area), !isClusterPortalArea(other) { stops.insert(.touchClusterPortal) }
        var target = end
        for attempt in 0..<3 {
            target = attempt == 1 ? target + sidewards : attempt == 2 ? end - sidewards : end
            var direction = target - start
            direction.z = 0
            direction.normalize()
            let move =
                predictClientMovement(
                    entity: -1, origin: start, presence: .normal, isOnGround: true, velocity: direction * speed,
                    commandMove: command, commandFrames: 3, maximumFrames: 30, frameTime: 0.1, stopEvents: stops,
                    stopArea: 0, visualize: false, engine: engine) ?? AASClientMove()
            if move.frames >= 30 { return false }
            if !move.stopEvent.isDisjoint(with: [.enterSlime, .enterLava, .touchClusterPortal]) { return false }
            var back = move.endPosition + direction * -64
            back.z += 1
            if traceAreas(from: move.endPosition, to: back, maximum: 10, engine: engine).contains(where: {
                $0.area == other
            }) {
                return true
            }
        }
        return false
    }
}
