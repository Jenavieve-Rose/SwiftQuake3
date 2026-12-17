// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Step_Barrier_WaterJump_WalkOffLedge`, its edge search)

import Quake3Foundation

/// The best pair of edges the step search found between two areas, one kind of first face at a time.
///
/// ``AASWorld/stepEdges(from:to:)`` fills one for the first area's ground faces and one for its horizontal
/// liquid faces; ``AASWorld/makeStepReachability(from:to:engine:)`` turns them into a reachability.
///
/// ```swift
/// let (ground, water) = stepEdges(from: area, to: other)
/// if ground.isFound, ground.height < settings.maximumStep { /* a step up */ }
/// ```
struct AASStepEdge {
    /// A Boolean value that indicates whether any pair was found.
    var isFound = false

    /// The height of the second area's edge above the first's, in units: below 0 when it is lower.
    var height: Float = 99999

    /// The length of the overlap of the two edges, in units.
    var length: Float = 0

    /// The first area's edge's number, without its sign.
    var edge: Int32 = 0

    /// The point on the first area's edge the movement starts from.
    var start = Vector3.zero

    /// The point on the second area's edge it goes to.
    var end = Vector3.zero

    /// The horizontal unit normal of the first area's edge, pointing into the second area.
    var normal = Vector3.zero

    /// Keeps a pair when it is lower, or about as low and longer.
    ///
    /// - Parameters:
    ///   - height: The pair's height.
    ///   - length: The length of its overlap.
    ///   - edge: The first area's edge's number.
    ///   - start: The start point.
    ///   - end: The end point.
    ///   - normal: The edge's normal.
    mutating func consider(
        height: Float, length: Float, edge: Int32, start: Vector3, end: Vector3, normal: Vector3
    ) {
        guard height < self.height || (height < self.height + 1 && length > self.length) else { return }
        self = AASStepEdge(
            isFound: true, height: height, length: length, edge: edge, start: start, end: end, normal: normal)
    }
}

extension AASWorld {
    /// Returns the best pairs of edges, one from a face of the first area and one from a ground face of the
    /// second, that lie in the same vertical plane and overlap across it.
    ///
    /// The first area's faces are its ground faces and, when it holds liquid, its faces whose plane faces at least
    /// 0.7 up (a liquid surface or floor), whose edges are taken the way round the area sees them. For each pair the
    /// heights of the two edges are compared at both ends of their overlap; when the two differ by a unit or more
    /// the end with the smaller rise is taken, otherwise the middle. As in id's code, the plane's distance is
    /// overwritten with each kept pair's height, so later pairs of the same first edge are tested against that.
    ///
    /// - Parameters:
    ///   - area: The first area.
    ///   - other: The second area.
    /// - Returns: The best pair from a ground face, and the best from a liquid face.
    func stepEdges(from area: Int32, to other: Int32) -> (ground: AASStepEdge, water: AASStepEdge) {
        var ground = AASStepEdge()
        var water = AASStepEdge()
        let up = Vector3(0, 0, 1)
        let swims = isSwimArea(area)
        let grounds = signedFaces(ofArea: other).map { file.faces[Int(abs($0))] }.filter { $0.flags.contains(.ground) }
        for signed in signedFaces(ofArea: area) {
            let faceSide = signed < 0
            let face = file.faces[Int(abs(signed))]
            let isGround = face.flags.contains(.ground)
            if !isGround {
                guard swims else { continue }
                let plane = file.planes[Int(face.plane ^ (faceSide ? 0 : 1))]
                if Double(plane.normal.dot(up)) < 0.7 { continue }
            }
            for signedEdge in signedEdges(ofFace: face) {
                var side = signedEdge < 0
                if !isGround { side = side == faceSide }
                let number = abs(signedEdge)
                let edge = file.edges[Int(number)]
                var v1 = file.vertexes[Int(side ? edge.start : edge.end)]
                var v2 = file.vertexes[Int(side ? edge.end : edge.start)]
                var normal = (v2 - v1).cross(up)
                normal.normalize()
                var distance = normal.dot(v1)
                for groundFace in grounds {
                    for otherEdge in signedEdges(ofFace: groundFace) {
                        let record = file.edges[Int(abs(otherEdge))]
                        var v3 = file.vertexes[Int(record.start)]
                        var v4 = file.vertexes[Int(record.end)]
                        let diff3 = Double(normal.dot(v3) - distance)
                        if diff3 < -0.1 || diff3 > 0.1 { continue }
                        let diff4 = Double(normal.dot(v4) - distance)
                        if diff4 < -0.1 || diff4 > 0.1 { continue }
                        let ort = up.cross(normal)
                        let ortDot = ort.dot(ort)
                        var x1 = v1.dot(ort) / ortDot
                        var x2 = v2.dot(ort) / ortDot
                        var x3 = v3.dot(ort) / ortDot
                        var x4 = v4.dot(ort) / ortDot
                        if x1 > x2 {
                            swap(&x1, &x2)
                            swap(&v1, &v2)
                        }
                        if x3 > x4 {
                            swap(&x3, &x4)
                            swap(&v3, &v4)
                        }
                        if x2 <= x3 || x4 <= x1 { continue }
                        let pair = Self.overlap(v1, v2, v3, v4, x1, x2, x3, x4)
                        var start: Vector3
                        var end: Vector3
                        if pair.rise1 > pair.rise2 - 1, pair.rise1 < pair.rise2 + 1 {
                            distance = pair.rise1
                            start = (pair.first1 + pair.first2) * 0.5
                            end = (pair.second1 + pair.second2) * 0.5
                        } else if pair.rise1 < pair.rise2 {
                            distance = pair.rise1
                            start = pair.first1
                            end = pair.second1
                        } else {
                            distance = pair.rise2
                            start = pair.first2
                            end = pair.second2
                        }
                        let length = (pair.second2 - pair.second1).length
                        if isGround {
                            ground.consider(
                                height: distance, length: length, edge: number, start: start, end: end, normal: normal)
                        } else {
                            water.consider(
                                height: distance, length: length, edge: number, start: start, end: end, normal: normal)
                        }
                    }
                }
            }
        }
        return (ground, water)
    }

    /// Returns the ends of the overlap of two edges sorted along a vertical plane, and the rise from the first edge
    /// to the second at each end.
    ///
    /// Edges that overlap to within half a unit at both ends use their own points. Otherwise each end of the overlap
    /// is the point of one edge, with the other edge's height there interpolated; ends within a tenth of a unit
    /// count as the same.
    ///
    /// - Parameters:
    ///   - v1: The first edge's end nearer the start of the plane.
    ///   - v2: The first edge's other end.
    ///   - v3: The second edge's end nearer the start of the plane.
    ///   - v4: The second edge's other end.
    ///   - x1: `v1`'s position along the plane.
    ///   - x2: `v2`'s position along the plane.
    ///   - x3: `v3`'s position along the plane.
    ///   - x4: `v4`'s position along the plane.
    /// - Returns: The rises and points at the overlap's two ends: `first` on the first edge, `second` on the second.
    private static func overlap(
        _ v1: Vector3, _ v2: Vector3, _ v3: Vector3, _ v4: Vector3, _ x1: Float, _ x2: Float, _ x3: Float,
        _ x4: Float
    ) -> (rise1: Float, rise2: Float, first1: Vector3, first2: Vector3, second1: Vector3, second2: Vector3) {
        let (y1, y2, y3, y4) = (v1.z, v2.z, v3.z, v4.z)
        let (d1, d2, d3, d4) = (Double(x1), Double(x2), Double(x3), Double(x4))
        if d1 - 0.5 < d3, d4 < d2 + 0.5, d3 - 0.5 < d1, d2 < d4 + 0.5 {
            return (y3 - y1, y4 - y2, v1, v2, v3, v4)
        }
        var rise1: Float
        var first1: Vector3
        var second1: Vector3
        if d1 > d3 - 0.1, d1 < d3 + 0.1 {
            (rise1, first1, second1) = (y3 - y1, v1, v3)
        } else if x1 < x3 {
            let y = y1 + (x3 - x1) * (y2 - y1) / (x2 - x1)
            (rise1, first1, second1) = (y3 - y, v3, v3)
            first1.z = y
        } else {
            let y = y3 + (x1 - x3) * (y4 - y3) / (x4 - x3)
            (rise1, first1, second1) = (y - y1, v1, v1)
            second1.z = y
        }
        var rise2: Float
        var first2: Vector3
        var second2: Vector3
        if d2 > d4 - 0.1, d2 < d4 + 0.1 {
            (rise2, first2, second2) = (y4 - y2, v2, v4)
        } else if x2 < x4 {
            let y = y3 + (x2 - x3) * (y4 - y3) / (x4 - x3)
            (rise2, first2, second2) = (y - y2, v2, v2)
            second2.z = y
        } else {
            let y = y1 + (x4 - x1) * (y2 - y1) / (x2 - x1)
            (rise2, first2, second2) = (y4 - y, v4, v4)
            first2.z = y
        }
        return (rise1, rise2, first1, first2, second1, second2)
    }
}
