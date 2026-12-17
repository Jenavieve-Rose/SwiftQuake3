// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Step_Barrier_WaterJump_WalkOffLedge`'s reachabilities,
// `AAS_Reachability_WalkOffLedge`)

import Quake3Foundation

extension AASWorld {
    /// Makes a step, water jump, barrier jump, walk or walk off a ledge between two areas that touch across a
    /// vertical plane; returns `true` if it did (`AAS_Reachability_Step_Barrier_WaterJump_WalkOffLedge`).
    ///
    /// From the best pairs of edges (``stepEdges(from:to:)``), in this order: a walk up less than a step
    /// (`phys_maxstep`); a water jump out of liquid that reaches `phys_maxwaterjump` below the edge, less than that
    /// and 24 units high, between areas a standing player fits in; a barrier jump up less than `phys_maxbarrier`,
    /// with no more than 16 units of liquid on the floor, between such areas; a walk down less than a step; or a
    /// walk off a ledge into the second area, through no cluster portal and no higher than `rs_maxfallheight`,
    /// costing more for falls that hurt.
    ///
    /// - Parameters:
    ///   - area: The area the reachability starts in, grounded or liquid.
    ///   - other: The area it leads to, grounded or liquid.
    ///   - engine: Where a full heap is reported, and what the fall is traced through.
    /// - Returns: Whether a reachability was made.
    mutating func makeStepReachability(from area: Int32, to other: Int32, engine: some BotLibraryImport) -> Bool {
        guard isGroundedArea(area) || isSwimArea(area), isGroundedArea(other) || isSwimArea(other),
            areBoxesNear(area, other, margin: 10, axes: 2)
        else { return false }
        let (ground, water) = stepEdges(from: area, to: other)
        func walk(_ type: AASTravel, _ time: UInt16) -> AASReachability {
            AASReachability(
                area: other, face: 0, edge: ground.edge,
                start: Self.doubleSum(ground.start, ground.normal, Self.walkStartInside),
                end: ground.end + ground.normal * Self.walkEndInside, travelType: type.rawValue, travelTime: time)
        }
        if ground.isFound, ground.height >= 0, ground.height < settings.maximumStep {
            let crouches = !isCrouchArea(area) && isCrouchArea(other)
            let time = crouches ? Self.travelTime(settings.startCrouchTime) : 0
            return addReachability(walk(.walk, time), from: area, engine: engine)
        }
        if water.isFound {
            var test = water.end + water.normal * -Self.insideUnits
            test.z -= settings.maximumWaterJump
            let below = areaNumber(at: test, engine: engine)
            if file.areaSettings[Int(below)].flags.contains(.liquid), water.height < settings.maximumWaterJump + 24,
                file.areaSettings[Int(area)].presence.contains(.normal),
                file.areaSettings[Int(other)].presence.contains(.normal)
            {
                let reachability = AASReachability(
                    area: other, face: 0, edge: water.edge, start: water.start,
                    end: water.end + water.normal * Self.waterJumpInside, travelType: AASTravel.waterJump.rawValue,
                    travelTime: Self.travelTime(settings.waterJumpTime))
                return addReachability(reachability, from: area, engine: engine)
            }
        }
        if ground.isFound, ground.height > 0, ground.height < settings.maximumBarrier,
            !water.isFound || ground.height - water.height < 16, !isCrouchArea(area), !isCrouchArea(other)
        {
            return addReachability(
                walk(.barrierJump, Self.travelTime(settings.barrierJumpTime)), from: area, engine: engine)
        }
        guard ground.isFound, ground.height < 0 else { return false }
        if ground.height > -settings.maximumStep {
            return addReachability(walk(.walk, 1), from: area, engine: engine)
        }
        let fall = ground.height
        guard settings.maximumFallHeight == 0 || abs(fall) < settings.maximumFallHeight else { return false }
        let landing = ground.end + ground.normal * Self.insideUnits
        var start = landing
        start.z = ground.start.z
        var end = landing
        end.z += 4
        var trace = traceClientBox(from: start, to: end, presence: .normal, passEntity: -1, engine: engine)
        guard !trace.startsInSolid, trace.fraction >= 1 else { return false }
        trace.endPosition.z += 1
        guard areaNumber(at: trace.endPosition, engine: engine) == other,
            !traceAreas(from: start, to: end, maximum: 10, engine: engine).contains(where: {
                isClusterPortalArea($0.area)
            })
        else { return false }
        var reachability = AASReachability(
            area: other, face: 0, edge: ground.edge, start: ground.start, end: landing,
            travelType: AASTravel.walkOffLedge.rawValue,
            travelTime: Self.fallTime(settings.startWalkOffLedgeTime, abs(Double(fall)), settings.gravity))
        if !isSwimArea(other), !isJumpPadArea(other) {
            if fallDelta(fall) > settings.fallDelta5 {
                reachability.travelTime = Self.travelTime(Float(reachability.travelTime) + settings.fallDamage5Time)
            }
            if fallDelta(fall) > settings.fallDelta10 {
                reachability.travelTime = Self.travelTime(Float(reachability.travelTime) + settings.fallDamage10Time)
            }
        }
        return addReachability(reachability, from: area, engine: engine)
    }

    /// Returns the travel time of a fall: `start` plus the height over gravity times 50, computed in double
    /// precision as id's `fabs` made it.
    ///
    /// - Parameters:
    ///   - start: The time to start the movement, in hundredths of a second.
    ///   - height: The height fallen, in units, at least 0.
    ///   - gravity: The gravity in units a second squared.
    /// - Returns: The time in hundredths of a second.
    static func fallTime(_ start: Float, _ height: Double, _ gravity: Float) -> UInt16 {
        travelTime(Double(start) + height * 50 / Double(gravity))
    }

    /// Makes the walks off ledges from a grounded area that liquid doesn't fill: down from each edge of its floor
    /// that leads past a gap (`AAS_Reachability_WalkOffLedge`).
    ///
    /// An edge of a ground face qualifies when another face of the area, not a ground face, shares it, and on the
    /// other side of that face is an area that isn't grounded, or whose faces at the edge aren't a floor. A crouching
    /// player dropped 1,000 units from 8 units past the edge's middle must land in another area, grounded or
    /// liquid, without slime or lava, that has no reachability from this one yet, through no cluster portal and no
    /// higher than `rs_maxfallheight`.
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - engine: Where a full heap is reported, and what the falls are traced through.
    mutating func makeWalkOffLedgeReachabilities(from area: Int32, engine: some BotLibraryImport) {
        guard isGroundedArea(area), !isSwimArea(area) else { return }
        let faces = signedFaces(ofArea: area)
        for signed in faces {
            let face = file.faces[Int(abs(signed))]
            guard face.flags.contains(.ground) else { continue }
            for edgeNumber in signedEdges(ofFace: face) {
                for signedWall in faces {
                    let wall = file.faces[Int(abs(signedWall))]
                    if wall.flags.contains(.ground) { continue }
                    for wallEdge in signedEdges(ofFace: wall) where abs(wallEdge) == abs(edgeNumber) {
                        let beyond = wall.frontArea == area ? wall.backArea : wall.frontArea
                        if file.areaSettings[Int(beyond)].flags.contains(.grounded),
                            !hasGap(beyond, edge: edgeNumber, besides: signedWall)
                        {
                            break
                        }
                        if !makeLedgeFall(from: area, face: face, edge: edgeNumber, engine: engine) { break }
                    }
                }
            }
        }
    }

    /// Returns `true` if the faces of an area at an edge, besides one, leave a gap there; otherwise, `false`.
    ///
    /// The first other face of `area` that has the edge decides: one that isn't solid, or a solid wall, is a gap;
    /// a floor isn't. An area with no such face has none.
    ///
    /// - Parameters:
    ///   - area: The area beyond the ledge.
    ///   - edge: The edge's number, either sign.
    ///   - face: The face shared with the ledge's area, either sign, which is skipped.
    /// - Returns: Whether there is a gap.
    private func hasGap(_ area: Int32, edge: Int32, besides face: Int32) -> Bool {
        for signed in signedFaces(ofArea: area) where abs(signed) != abs(face) {
            let candidate = file.faces[Int(abs(signed))]
            guard signedEdges(ofFace: candidate).contains(where: { abs($0) == abs(edge) }) else { continue }
            if !candidate.flags.contains(.solid) { return true }
            return !candidate.flags.contains(.ground)
        }
        return false
    }

    /// Makes one walk off a ledge from the middle of an edge; returns `false` where id's loop stopped looking at
    /// the face with the edge, made or not.
    ///
    /// - Parameters:
    ///   - area: The area the ledge is in.
    ///   - face: The ground face with the edge.
    ///   - edge: The edge's number, below 0 when the face turns it round.
    ///   - engine: Where a full heap is reported, and what the fall is traced through.
    /// - Returns: `true` if the reachability was made and the search goes on.
    private mutating func makeLedgeFall(
        from area: Int32, face: AASFace, edge: Int32, engine: some BotLibraryImport
    ) -> Bool {
        let record = file.edges[Int(abs(edge))]
        let side = edge < 0
        let v1 = file.vertexes[Int(side ? record.end : record.start)]
        let v2 = file.vertexes[Int(side ? record.start : record.end)]
        var direction = file.planes[Int(face.plane)].normal.cross(v2 - v1)
        direction.normalize()
        let middle = (v1 + v2) * 0.5 + direction * 8
        var bottom = middle
        bottom.z -= 1000
        let trace = traceClientBox(from: middle, to: bottom, presence: .crouch, passEntity: -1, engine: engine)
        guard !trace.startsInSolid else { return false }
        let landing = areaNumber(at: trace.endPosition, engine: engine)
        guard landing != area, !construction.hasReachability(from: area, to: landing),
            isGroundedArea(landing) || isSwimArea(landing), !isLavaArea(landing), !isSlimeArea(landing),
            !traceAreas(from: middle, to: bottom, maximum: 10, engine: engine).contains(where: {
                isClusterPortalArea($0.area)
            })
        else { return false }
        let fall = Double(middle.z - trace.endPosition.z)
        if settings.maximumFallHeight != 0, abs(fall) > Double(settings.maximumFallHeight) { return false }
        var reachability = AASReachability(
            area: landing, face: 0, edge: edge, start: middle, end: trace.endPosition,
            travelType: AASTravel.walkOffLedge.rawValue,
            travelTime: Self.fallTime(settings.startWalkOffLedgeTime, abs(fall), settings.gravity))
        if !isSwimArea(landing), !isJumpPadArea(landing) {
            let height = middle.z - trace.endPosition.z
            if fallDelta(height) > settings.fallDelta5 {
                reachability.travelTime = Self.travelTime(Float(reachability.travelTime) + settings.fallDamage5Time)
            } else if fallDelta(height) > settings.fallDelta10 {
                reachability.travelTime = Self.travelTime(Float(reachability.travelTime) + settings.fallDamage10Time)
            }
        }
        return addReachability(reachability, from: area, engine: engine)
    }
}
