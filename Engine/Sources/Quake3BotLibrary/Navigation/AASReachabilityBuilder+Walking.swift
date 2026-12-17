// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Swim`, `AAS_Reachability_EqualFloorHeight`,
// `INSIDEUNITS`, `INSIDEUNITS_WALKEND`, `INSIDEUNITS_WALKSTART`, `INSIDEUNITS_WATERJUMP`)

import Quake3Foundation

extension AASWorld {
    /// How far into an area a reachability's end is placed, in units (`INSIDEUNITS`).
    static let insideUnits: Float = 2

    /// How far into the next area a walk's end is placed, in units (`INSIDEUNITS_WALKEND`).
    static let walkEndInside: Float = 5

    /// How far into the area a walk's start is placed, in units, a double as id's constant was
    /// (`INSIDEUNITS_WALKSTART`).
    static let walkStartInside = 0.1

    /// How far past the edge a water jump's end is placed, in units (`INSIDEUNITS_WATERJUMP`).
    static let waterJumpInside: Float = 15

    /// Returns `true` if two areas' boxes come within `margin` of each other along the first `axes` axes;
    /// otherwise, `false`.
    ///
    /// - Parameters:
    ///   - area: The first area.
    ///   - other: The second area.
    ///   - margin: The gap allowed, in units.
    ///   - axes: 2 for x and y, 3 for all three.
    /// - Returns: Whether neither box is more than `margin` beyond the other on those axes.
    func areBoxesNear(_ area: Int32, _ other: Int32, margin: Float, axes: Int) -> Bool {
        let first = file.areas[Int(area)]
        let second = file.areas[Int(other)]
        for axis in 0..<axes {
            if first.mins[axis] > second.maxs[axis] + margin { return false }
            if first.maxs[axis] < second.mins[axis] - margin { return false }
        }
        return true
    }

    /// Returns the face numbers an area's face index lists, with their signs: below 0 when the area is behind the
    /// face.
    ///
    /// - Parameter area: The area.
    /// - Returns: The signed face numbers, in the index's order.
    func signedFaces(ofArea area: Int32) -> [Int32] {
        let record = file.areas[Int(area)]
        return (0..<max(0, record.faceCount)).map { file.faceIndex[Int(record.firstFace + $0)] }
    }

    /// Returns the edge numbers a face's edge index lists, with their signs: below 0 for an edge turned round.
    ///
    /// - Parameter face: The face.
    /// - Returns: The signed edge numbers, in the index's order.
    func signedEdges(ofFace face: AASFace) -> [Int32] {
        (0..<max(0, face.edgeCount)).map { file.edgeIndex[Int(face.firstEdge + $0)] }
    }

    /// Makes a swim reachability between two liquid areas that share a face with liquid at its centre; returns
    /// `true` if it did (`AAS_Reachability_Swim`).
    ///
    /// The second area must let a player stand. The reachability goes from the face's centre two units into the
    /// second area; it costs 1, or 201 when the second area holds less than 800 cubic units.
    ///
    /// - Parameters:
    ///   - area: The area the reachability starts in.
    ///   - other: The area it leads to.
    ///   - engine: Where a full heap is reported, and what gives the contents at the face's centre.
    /// - Returns: Whether a reachability was made.
    mutating func makeSwimReachability(from area: Int32, to other: Int32, engine: some BotLibraryImport) -> Bool {
        guard isSwimArea(area), isSwimArea(other), file.areaSettings[Int(other)].presence.contains(.normal),
            areBoxesNear(area, other, margin: 10, axes: 3)
        else { return false }
        let others = signedFaces(ofArea: other).map { abs($0) }
        for signed in signedFaces(ofArea: area) {
            let face = abs(signed)
            for candidate in others where candidate == face {
                let start = centre(ofFace: face)
                guard engine.pointContents(at: start) & Self.liquidContents != 0 else { continue }
                let side: Int32 = signed < 0 ? 1 : 0
                let plane = file.planes[Int(file.faces[Int(face)].plane ^ side)]
                let time: UInt16 = volume(ofArea: other) < 800 ? 201 : 1
                let reachability = AASReachability(
                    area: other, face: face, edge: 0, start: start, end: start + plane.normal * -Self.insideUnits,
                    travelType: AASTravel.swim.rawValue, travelTime: time)
                return addReachability(reachability, from: area, engine: engine)
            }
        }
        return false
    }

    /// Makes a walk between two grounded areas whose ground faces share an edge; returns `true` if it did
    /// (`AAS_Reachability_EqualFloorHeight`).
    ///
    /// The second area may not start above the first's top. Of the shared edges the lowest is taken, or one within
    /// a unit of it that is longer. The walk starts a tenth of a unit before the edge's middle and ends five units
    /// past it, an eighth of a unit up; it costs 1, plus `rs_startcrouch` into an area where only crouching fits.
    ///
    /// - Parameters:
    ///   - area: The area the reachability starts in.
    ///   - other: The area it leads to.
    ///   - engine: Where a full heap is reported.
    /// - Returns: Whether a reachability was made.
    mutating func makeEqualFloorReachability(
        from area: Int32, to other: Int32, engine: some BotLibraryImport
    ) -> Bool {
        guard isGroundedArea(area), isGroundedArea(other), areBoxesNear(area, other, margin: 10, axes: 2),
            file.areas[Int(other)].mins.z <= file.areas[Int(area)].maxs.z
        else { return false }
        var bestHeight: Float = 99999
        var bestLength: Float = 0
        var best: AASReachability?
        let grounds = signedFaces(ofArea: other).map { file.faces[Int(abs($0))] }.filter { $0.flags.contains(.ground) }
        for signed in signedFaces(ofArea: area) {
            let face = file.faces[Int(abs(signed))]
            guard face.flags.contains(.ground) else { continue }
            let edges = signedEdges(ofFace: face)
            for ground in grounds {
                let otherEdges = signedEdges(ofFace: ground).map { abs($0) }
                for number in edges {
                    for otherNumber in otherEdges where otherNumber == abs(number) {
                        let edge = file.edges[Int(abs(number))]
                        let first = file.vertexes[Int(edge.start)]
                        let second = file.vertexes[Int(edge.end)]
                        let length = (second - first).length
                        var start = (first + second) * 0.5
                        var end = start
                        let along = number < 0 ? second - first : first - second
                        var normal = along.cross(file.planes[Int(ground.plane)].normal)
                        normal.normalize()
                        end += normal * Self.walkEndInside
                        start = Self.doubleSum(start, normal, Self.walkStartInside)
                        end.z += 0.125
                        let height = start.z
                        if height < bestHeight || (height < bestHeight + 1 && length > bestLength) {
                            bestHeight = height
                            bestLength = length
                            best = AASReachability(
                                area: other, face: 0, edge: number, start: start, end: end,
                                travelType: AASTravel.walk.rawValue, travelTime: 1)
                        }
                    }
                }
            }
        }
        guard var reachability = best else { return false }
        if !isCrouchArea(area), isCrouchArea(other) {
            reachability.travelTime = Self.travelTime(1 + settings.startCrouchTime)
        }
        return addReachability(reachability, from: area, engine: engine)
    }

    /// Returns `base + direction * scale` with each component computed in double precision and rounded once, as
    /// id's `VectorMA` with a double constant computed it.
    ///
    /// - Parameters:
    ///   - base: The point moved.
    ///   - direction: The direction.
    ///   - scale: The double constant.
    /// - Returns: The moved point.
    static func doubleSum(_ base: Vector3, _ direction: Vector3, _ scale: Double) -> Vector3 {
        Vector3(
            doubleSum(base.x, direction.x, scale), doubleSum(base.y, direction.y, scale),
            doubleSum(base.z, direction.z, scale))
    }
}
