// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Ladder`)

import Quake3Foundation

extension AASWorld {
    /// Makes the reachabilities between two ladder areas whose ladder faces share an edge; returns `true` if it did
    /// (`AAS_Reachability_Ladder`).
    ///
    /// Of the shared edges, the one whose two faces are each larger than any before is taken. With both faces
    /// vertical, bending less than about 45 degrees, along an edge that isn't vertical, the bot climbs both ways.
    /// With the first vertical and the second a floor, it climbs up and walks off down. With only the first
    /// vertical, a standing player dropped from 5 units out from the middle of its lowest edge lands in an area
    /// without vertical ladder faces: when that is within a jump's height, the bot climbs down and jumps up.
    ///
    /// id's code compared the faces' and the edge's slopes with `abs`, which cuts a float to a whole number, so
    /// "vertical" means the plane's normal is less than 1 up, and "not vertical" an edge less than 1 unit high;
    /// the port does the same.
    ///
    /// - Parameters:
    ///   - area: The first ladder area.
    ///   - other: The second.
    ///   - engine: Where a full heap is reported, and what the drop is traced through.
    /// - Returns: Whether reachabilities were made.
    mutating func makeLadderReachability(from area: Int32, to other: Int32, engine: some BotLibraryImport) -> Bool {
        guard isLadderArea(area), isLadderArea(other),
            let shared = sharedLadderEdge(area, other)
        else { return false }
        let record = file.edges[Int(abs(shared.edge))]
        let flip = shared.edge < 0
        let v1 = file.vertexes[Int(flip ? record.end : record.start)]
        let v2 = file.vertexes[Int(flip ? record.start : record.end)]
        let face1 = file.faces[Int(abs(shared.face1))]
        let face2 = file.faces[Int(abs(shared.face2))]
        let plane1 = file.planes[Int(face1.plane ^ (shared.face1 < 0 ? 1 : 0))]
        let plane2 = file.planes[Int(face2.plane ^ (shared.face2 < 0 ? 1 : 0))]
        let along = v2 - v1
        var direction = plane1.normal.cross(along)
        direction.normalize()
        let middle = (v1 + v2) * 0.5
        let point1 = middle + direction * -32
        let point2 = middle + direction * 32
        let vertical1 = Self.cIntegerAbs(plane1.normal.dot(Self.up)) == 0
        let vertical2 = Self.cIntegerAbs(plane2.normal.dot(Self.up)) == 0
        guard vertical1 || vertical2 else { return false }
        let edge = abs(shared.edge)
        func link(_ to: Int32, _ face: Int32, _ start: Vector3, _ end: Vector3, _ type: AASTravel) -> AASReachability {
            AASReachability(
                area: to, face: face, edge: edge, start: start, end: end, travelType: type.rawValue,
                travelTime: 10)
        }
        if vertical1, vertical2, Double(plane1.normal.dot(plane2.normal)) > 0.7,
            Self.cIntegerAbs(along.dot(Self.up)) == 0
        {
            guard
                addReachability(
                    link(other, shared.face1, point1, point2 + plane1.normal * -3, .ladder), from: area, engine: engine)
            else { return false }
            return addReachability(
                link(area, shared.face2, point2, point1 + plane1.normal * -3, .ladder), from: other, engine: engine)
        }
        if vertical1, face2.flags.contains(.ground) {
            var top = point2
            top.z += 16
            guard
                addReachability(
                    link(other, shared.face1, point1, top + plane1.normal * -15, .ladder), from: area, engine: engine)
            else { return false }
            return addReachability(link(area, shared.face2, point2, point1, .walkOffLedge), from: other, engine: engine)
        }
        guard vertical1 else { return false }
        return makeLadderFootReachability(from: area, face: shared.face1, engine: engine)
    }

    /// Returns the ladder faces of two areas that share an edge, the pair with the largest faces, and the edge as
    /// the first face lists it.
    ///
    /// - Parameters:
    ///   - area: The first area.
    ///   - other: The second area.
    /// - Returns: The two faces' and the edge's signed numbers, or `nil` when no ladder faces share an edge.
    private func sharedLadderEdge(_ area: Int32, _ other: Int32) -> (face1: Int32, face2: Int32, edge: Int32)? {
        var best: (face1: Int32, face2: Int32, edge: Int32)?
        var bestArea1: Float = -9999
        var bestArea2: Float = -9999
        for signed1 in signedFaces(ofArea: area) {
            let face1 = file.faces[Int(abs(signed1))]
            guard face1.flags.contains(.ladder) else { continue }
            for signed2 in signedFaces(ofArea: other) {
                let face2 = file.faces[Int(abs(signed2))]
                guard face2.flags.contains(.ladder) else { continue }
                let edges2 = signedEdges(ofFace: face2).map { abs($0) }
                guard let edge = signedEdges(ofFace: face1).first(where: { edges2.contains(abs($0)) }) else {
                    continue
                }
                let area1 = surfaceArea(ofFace: face1)
                let area2 = surfaceArea(ofFace: face2)
                if area1 > bestArea1, area2 > bestArea2 {
                    (bestArea1, bestArea2) = (area1, area2)
                    best = (signed1, signed2, edge)
                }
            }
        }
        return best
    }

    /// Makes the climb down from a vertical ladder face's lowest edge to the area below, and the jump back up;
    /// returns `true` if it did.
    ///
    /// - Parameters:
    ///   - area: The ladder area.
    ///   - face: The vertical ladder face's signed number.
    ///   - engine: Where a full heap is reported, and what the drop is traced through.
    /// - Returns: Whether the reachabilities were made.
    private mutating func makeLadderFootReachability(
        from area: Int32, face: Int32, engine: some BotLibraryImport
    ) -> Bool {
        let ladder = file.faces[Int(abs(face))]
        var lowest = Vector3(0, 0, 99999)
        var lowestEdge: Int32 = 0
        for signed in signedEdges(ofFace: ladder) {
            let edge = file.edges[Int(abs(signed))]
            let middle = (file.vertexes[Int(edge.start)] + file.vertexes[Int(edge.end)]) * 0.5
            if middle.z < lowest.z { (lowest, lowestEdge) = (middle, abs(signed)) }
        }
        let plane = file.planes[Int(ladder.plane)]
        var start = lowest + plane.normal * 5
        var end = start
        start.z += 5
        end.z -= 100
        var trace = traceClientBox(from: start, to: end, presence: .normal, passEntity: -1, engine: engine)
        trace.endPosition.z += 1
        let below = areaNumber(at: trace.endPosition, engine: engine)
        let hasVerticalLadder = signedFaces(ofArea: below).contains {
            let candidate = file.faces[Int(abs($0))]
            return candidate.flags.contains(.ladder)
                && Self.cIntegerAbs(file.planes[Int(candidate.plane)].normal.dot(Self.up)) == 0
        }
        guard !hasVerticalLadder, below != area, !construction.hasReachability(from: area, to: below),
            !construction.hasReachability(from: below, to: area),
            start.z - trace.endPosition.z < maximumJumpHeight(settings.jumpVelocity)
        else { return false }
        let down = AASReachability(
            area: below, face: face, edge: lowestEdge, start: lowest, end: trace.endPosition,
            travelType: AASTravel.ladder.rawValue, travelTime: 10)
        guard addReachability(down, from: area, engine: engine) else { return false }
        var top = lowest + plane.normal * -5
        top.z += 10
        let up = AASReachability(
            area: area, face: face, edge: lowestEdge, start: trace.endPosition, end: top,
            travelType: AASTravel.jump.rawValue, travelTime: 10)
        return addReachability(up, from: below, engine: engine)
    }

    /// Returns a float cut to a whole number and made positive, as C's integer `abs` does with a float argument.
    ///
    /// - Parameter value: The float.
    /// - Returns: The magnitude of its whole part, saturated as arm64 converts.
    static func cIntegerAbs(_ value: Float) -> Int32 {
        let whole = truncatedInt32(value)
        return whole == .min ? .min : abs(whole)
    }
}
