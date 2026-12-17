// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_FindFaceReachabilities`, `AAS_Reachability_FuncBobbing`)

import Quake3Foundation

extension AASWorld {
    /// Makes the rides on `func_bobbing` platforms: from the floors beside one end of the platform's movement to
    /// those beside the other (`AAS_Reachability_FuncBobbing`).
    ///
    /// The platform moves `height` (32 by default) each way from its middle along x, y or z (`spawnflags` 1, 2 or
    /// neither). The areas a bot can step onto the platform from at one end (``platformApproaches(_:plane:towards:)``)
    /// are joined to those it can step off to at the other; platforms that move up and down get rides both ways.
    /// A ride's start is moved onto the platform, where a line from it towards the platform enters the next area;
    /// its edge holds both ends of the movement along the axis as 16-bit halves, its face the spawn flags and model.
    ///
    /// - Parameter engine: Where messages are printed, what gives the platforms' bounds, and what the paths are
    ///   traced through.
    mutating func makeBobbingReachabilities(engine: some BotLibraryImport) {
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            guard className(ofEntity: entity, engine: engine) == "func_bobbing" else { continue }
            var height = bspEntities.float(forKey: "height", in: entity, engine: engine) ?? 0
            if height == 0 { height = 32 }
            guard let model = entityValue("model", of: entity, engine: engine) else {
                engine.print(.error, "func_bobbing without model\n")
                continue
            }
            let modelNumber = Self.modelNumber(model)
            guard modelNumber > 0 else {
                engine.print(.error, "func_bobbing with invalid model number\n")
                continue
            }
            let offset = bspEntities.vector(forKey: "origin", in: entity, engine: engine) ?? .zero
            let bounds = engine.modelBounds(model: modelNumber, angles: .zero)
            let mins = bounds.mins + offset
            let maxs = bounds.maxs + offset
            let middle = (mins + maxs) * 0.5
            let flags = bspEntities.integer(forKey: "spawnflags", in: entity, engine: engine) ?? 0
            let axis = flags & 1 != 0 ? 0 : flags & 2 != 0 ? 1 : 2
            var moveStart = middle
            var moveEnd = middle
            moveStart[axis] -= height
            moveEnd[axis] += height
            let startCorners = Self.platformCorners(moveStart, mins, maxs, middle)
            let endCorners = Self.platformCorners(moveEnd, mins, maxs, middle)
            let startPlane = AASPlane(normal: Vector3(0, 0, 1), distance: startCorners[0].z, type: 0)
            let endPlane = AASPlane(normal: Vector3(0, 0, 1), distance: endCorners[0].z, type: 0)
            var startTop = moveStart
            startTop.z += maxs.z - middle.z + 24
            var endTop = moveEnd
            endTop.z += maxs.z - middle.z + 24
            guard areaNumber(at: startTop, engine: engine) != 0, areaNumber(at: endTop, engine: engine) != 0 else {
                continue
            }
            let ends = (Self.truncatedInt32(moveStart[axis]), Self.truncatedInt32(moveEnd[axis]))
            let type = AASTravel.functionBob.rawValue | teamTravelFlags(ofEntity: entity, engine: engine)
            for direction in 0..<2 {
                let from = direction == 0 ? (startCorners, startPlane, startTop) : (endCorners, endPlane, endTop)
                let to = direction == 0 ? (endCorners, endPlane) : (startCorners, startPlane)
                var starts = platformApproaches(from.0, plane: from.1, towards: true, engine: engine)
                let landings = platformApproaches(to.0, plane: to.1, towards: false, engine: engine)
                let edge = direction == 0 ? (ends.0 << 16) | (ends.1 & 0xFFFF) : (ends.1 << 16) | (ends.0 & 0xFFFF)
                for index in starts.indices {
                    for landing in landings {
                        var heading = starts[index].start - from.2
                        heading.z = 0
                        heading.normalize()
                        var start = starts[index].start + heading
                        start.z += 1
                        var end = starts[index].start + heading * 16
                        end.z += 1
                        let crossed = traceAreas(from: start, to: end, maximum: 10, engine: engine)
                        guard !crossed.isEmpty else { continue }
                        starts[index].start = crossed.count > 1 ? crossed[1].point : end
                        guard areaNumber(at: starts[index].start, engine: engine) != 0,
                            areaNumber(at: landing.end, engine: engine) != 0
                        else { continue }
                        let reachability = AASReachability(
                            area: landing.area, face: (flags << 16) | modelNumber, edge: edge,
                            start: starts[index].start, end: landing.end, travelType: type,
                            travelTime: Self.travelTime(settings.funcBobTime))
                        addReachability(reachability, from: starts[index].area, engine: engine)
                    }
                }
                construction.heapCount -= starts.count + landings.count
                if flags & 3 == 0 { break }
            }
        }
    }

    /// Returns the four top corners of a platform at one end of its movement, raised 24 units to a player's origin.
    ///
    /// - Parameters:
    ///   - position: The platform's middle at that end.
    ///   - mins: The platform's lower corner at rest.
    ///   - maxs: Its upper corner at rest.
    ///   - middle: Its middle at rest.
    /// - Returns: The corners, in id's order round the top.
    private static func platformCorners(_ position: Vector3, _ mins: Vector3, _ maxs: Vector3, _ middle: Vector3)
        -> [Vector3]
    {
        let offsets = [
            (maxs.x - middle.x, maxs.y - middle.y), (maxs.x - middle.x, mins.y - middle.y),
            (mins.x - middle.x, mins.y - middle.y), (mins.x - middle.x, maxs.y - middle.y),
        ]
        return offsets.map { offset in
            var corner = position
            corner.z += maxs.z - middle.z
            corner.z += 24
            corner.x += offset.0
            corner.y += offset.1
            return corner
        }
    }

    /// Returns the areas whose floors come within 192 units of a platform's top, with the point a bot leaves the
    /// floor from and the point it reaches on the platform, or the reverse (`AAS_FindFaceReachabilities`).
    ///
    /// For each area the nearest points between its ground faces' edges and the platform's (``AASClosestEdgePoints``)
    /// are taken. The gap may be no more than twice the longest jump across, the platform no more than 32 units
    /// higher and 128 units lower, and a gap of more than 32 units must be possible to fall across. Where the
    /// floor's point isn't over its face, the platform may only be lower. The points are raised a unit. Each counts
    /// as a link of id's heap until its caller lets it go; the list is newest first, as id's was.
    ///
    /// - Parameters:
    ///   - corners: The platform top's corners.
    ///   - plane: The platform top's plane.
    ///   - towards: Whether the movement goes towards the platform, so the floor's point is the start.
    ///   - engine: Where a full heap is reported.
    /// - Returns: The areas with their start and end points.
    private mutating func platformApproaches(
        _ corners: [Vector3], plane: AASPlane, towards: Bool, engine: some BotLibraryImport
    ) -> [(area: Int32, start: Vector3, end: Vector3)] {
        var found: [(area: Int32, start: Vector3, end: Vector3)] = []
        var closest = AASClosestEdgePoints()
        var bestFace: Int32 = 0
        var bestPlane: AASPlane?
        for area in Int32(1)..<Int32(max(1, file.areas.count)) {
            closest.distance = 999_999
            for signed in signedFaces(ofArea: area) {
                let face = file.faces[Int(abs(signed))]
                guard face.flags.contains(.ground) else { continue }
                let facePlane = file.planes[Int(face.plane)]
                for number in signedEdges(ofFace: face) {
                    let edge = file.edges[Int(abs(number))]
                    for index in corners.indices {
                        let before = closest.distance
                        closest.consider(
                            file.vertexes[Int(edge.start)], file.vertexes[Int(edge.end)], corners[index],
                            corners[(index + 1) % corners.count], plane1: facePlane, plane2: plane)
                        if closest.distance < before { (bestFace, bestPlane) = (signed, facePlane) }
                    }
                }
            }
            if closest.distance > 192 { continue }
            closest.start1 = (closest.start1 + closest.start2) * 0.5
            closest.end1 = (closest.end1 + closest.end2) * 0.5
            if !towards { (closest.start1, closest.end1) = (closest.end1, closest.start1) }
            var across = closest.end1 - closest.start1
            across.z = 0
            let distance = across.length
            if distance > 2 * maximumJumpDistance(settings.jumpVelocity) { continue }
            if closest.end1.z - 32 > closest.start1.z { continue }
            if closest.end1.z < closest.start1.z - 128 { continue }
            if distance > 32, !horizontalVelocityForJump(0, from: closest.start1, to: closest.end1).isPossible {
                continue
            }
            closest.start1.z += 1
            closest.end1.z += 1
            guard let floor = bestPlane else { continue }
            var test = towards ? closest.end1 : closest.start1
            test.z = 0
            test.z = (floor.distance - floor.normal.dot(test)) / floor.normal.z
            if !isPoint(test, insideFace: abs(bestFace), epsilon: 0.1), closest.end1.z - 16 > closest.start1.z {
                continue
            }
            guard construction.allocate(engine: engine) else { return found }
            found.insert((area, closest.start1, closest.end1), at: 0)
        }
        return found
    }
}
