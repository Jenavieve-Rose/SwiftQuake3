// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_sample.c (`AAS_PresenceTypeBoundingBox`, `AAS_PointAreaNum`, `AAS_AreaCluster`,
// `AAS_AreaPresenceType`, `AAS_PointPresenceType`, `AAS_BoxOriginDistanceFromPlane`, `AAS_InsideFace`,
// `AAS_PointInsideFace`, `AAS_AreaGroundFace`, `AAS_FacePlane`, `AAS_TraceEndFace`, `AAS_AreaInfo`,
// `AAS_PlaneFromNum`)

public import Quake3Foundation

extension AASWorld {
    /// Returns the box a player has in a way of being present (`AAS_PresenceTypeBoundingBox`).
    ///
    /// ```swift
    /// let box = world.presenceBoundingBox(.normal, engine: engine)  // (-15, -15, -24)…(15, 15, 32)
    /// ```
    ///
    /// - Parameters:
    ///   - presence: ``AASPresence/normal`` or ``AASPresence/crouch``; anything else prints a fatal message and
    ///     gets the crouching box, as in id's code.
    ///   - engine: Where the message is printed.
    /// - Returns: The box's corners, relative to the origin.
    public func presenceBoundingBox(
        _ presence: AASPresence, engine: some BotLibraryImport
    ) -> (mins: Vector3, maxs: Vector3) {
        if let box = presence.boundingBox { return box }
        engine.print(.fatal, "AAS_PresenceTypeBoundingBox: unknown presence type\n")
        return (Vector3(-15, -15, -24), Vector3(15, 15, 8))
    }

    /// Returns the number of the area a point is in (`AAS_PointAreaNum`).
    ///
    /// The point goes down the tree from node 1, to the front child when it is in front of the node's plane and
    /// to the back child otherwise, until it reaches an area or solid.
    ///
    /// ```swift
    /// let area = world.areaNumber(at: origin, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - engine: Where an error is printed when no file is loaded.
    /// - Returns: The area's number, or 0 in solid or when no file is loaded.
    public func areaNumber(at point: Vector3, engine: some BotLibraryImport) -> Int32 {
        guard isLoaded else {
            engine.print(.error, "AAS_PointAreaNum: aas not loaded\n")
            return 0
        }
        var node: Int32 = 1
        while node > 0 {
            let entry = file.nodes[Int(node)]
            let plane = file.planes[Int(entry.plane)]
            node = entry.child(back: !(point.dot(plane.normal) - plane.distance > 0))
        }
        return -node
    }

    /// Returns an area's cluster, or minus its portal (`AAS_AreaCluster`).
    ///
    /// - Parameters:
    ///   - area: The area's number.
    ///   - engine: Where an error is printed for a number out of range.
    /// - Returns: The cluster, or 0 for a number out of range.
    public func cluster(ofArea area: Int32, engine: some BotLibraryImport) -> Int32 {
        guard area > 0, Int(area) < file.areas.count else {
            engine.print(.error, "AAS_AreaCluster: invalid area number\n")
            return 0
        }
        return file.areaSettings[Int(area)].cluster
    }

    /// Returns the ways a player can be present in an area (`AAS_AreaPresenceType`).
    ///
    /// - Parameters:
    ///   - area: The area's number.
    ///   - engine: Where an error is printed for a number out of range.
    /// - Returns: The ways, or none when no file is loaded or the number is out of range.
    public func presence(ofArea area: Int32, engine: some BotLibraryImport) -> AASPresence {
        guard isLoaded else { return [] }
        guard area > 0, Int(area) < file.areas.count else {
            engine.print(.error, "AAS_AreaPresenceType: invalid area number\n")
            return []
        }
        return file.areaSettings[Int(area)].presence
    }

    /// Returns the ways a player can be present at a point (`AAS_PointPresenceType`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - engine: Where errors are printed.
    /// - Returns: The ways of the point's area, ``AASPresence/none`` in solid, and none when no file is loaded.
    public func presence(at point: Vector3, engine: some BotLibraryImport) -> AASPresence {
        guard isLoaded else { return [] }
        let area = areaNumber(at: point, engine: engine)
        return area == 0 ? .none : file.areaSettings[Int(area)].presence
    }

    /// Returns how far a box's origin is from a plane when the box first touches it
    /// (`AAS_BoxOriginDistanceFromPlane`).
    ///
    /// The corner of the box that meets the plane first is taken for each axis whose normal component is more than
    /// 0.001 from 0, and 0 for the others; the result is that corner's distance along the reversed normal.
    ///
    /// - Parameters:
    ///   - normal: The plane's normal.
    ///   - mins: The box's lower corner.
    ///   - maxs: The box's upper corner.
    ///   - isBackSide: Whether the box is behind the plane, which swaps the corners.
    /// - Returns: The distance.
    public static func boxOriginDistanceFromPlane(
        normal: Vector3, mins: Vector3, maxs: Vector3, backSide isBackSide: Bool
    ) -> Float {
        var corner = Vector3.zero
        for axis in 0..<3 {
            if Double(normal[axis]) > 0.001 {
                corner[axis] = isBackSide ? maxs[axis] : mins[axis]
            } else if Double(normal[axis]) < -0.001 {
                corner[axis] = isBackSide ? mins[axis] : maxs[axis]
            }
        }
        return corner.dot(-normal)
    }

    /// Returns `true` if a point is inside a face's edges seen along a normal; otherwise, `false` (`AAS_InsideFace`).
    ///
    /// - Parameters:
    ///   - face: The face.
    ///   - normal: The direction it is seen along.
    ///   - point: The point.
    ///   - epsilon: How far outside an edge still counts as inside.
    /// - Returns: Whether the point is inside, `false` when no file is loaded.
    func isInside(_ face: AASFace, normal: Vector3, point: Vector3, epsilon: Float) -> Bool {
        guard isLoaded else { return false }
        return (0..<Int(face.edgeCount)).allSatisfy { offset in
            let number = file.edgeIndex[Int(face.firstEdge) + offset]
            let ends = file.edges[Int(number.magnitude)].vertexes(reversed: number < 0)
            let first = file.vertexes[Int(ends.first)]
            let separator = (file.vertexes[Int(ends.second)] - first).cross(normal)
            return !((point - first).dot(separator) < -epsilon)
        }
    }

    /// Returns `true` if a point is inside a face's edges seen along the face's plane; otherwise, `false`
    /// (`AAS_PointInsideFace`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - face: The face's number.
    ///   - epsilon: How far outside an edge still counts as inside.
    /// - Returns: Whether the point is inside, `false` when no file is loaded.
    public func isPoint(_ point: Vector3, insideFace face: Int32, epsilon: Float) -> Bool {
        guard isLoaded else { return false }
        let entry = file.faces[Int(face)]
        return isInside(entry, normal: file.planes[Int(entry.plane)].normal, point: point, epsilon: epsilon)
    }

    /// Returns the ground face of an area that a point is over (`AAS_AreaGroundFace`).
    ///
    /// - Parameters:
    ///   - area: The area's number.
    ///   - point: The point.
    /// - Returns: The face's number, or `nil` when the point is over none or no file is loaded.
    public func groundFace(ofArea area: Int32, under point: Vector3) -> Int32? {
        guard isLoaded else { return nil }
        let entry = file.areas[Int(area)]
        for offset in 0..<Int(entry.faceCount) {
            let number = file.faceIndex[Int(entry.firstFace) + offset].magnitude
            let face = file.faces[Int(number)]
            guard face.flags.contains(.ground) else { continue }
            // id negates the whole vector, so the zeros of a downward normal are negative.
            let up = file.planes[Int(face.plane)].normal.z < 0 ? -Vector3(0, 0, 1) : Vector3(0, 0, 1)
            if isInside(face, normal: up, point: point, epsilon: 0.01) { return Int32(number) }
        }
        return nil
    }

    /// Returns a face's plane (`AAS_FacePlane`).
    ///
    /// - Parameter face: The face's number.
    /// - Returns: The plane.
    public func plane(ofFace face: Int32) -> AASPlane { file.planes[Int(file.faces[Int(face)].plane)] }

    /// Returns the face of the trace's last area that its end is on (`AAS_TraceEndFace`).
    ///
    /// - Parameter trace: A trace through the areas.
    /// - Returns: The face's number, or `nil` when the trace started in solid, ended on no face of the area, or
    ///   no file is loaded.
    public func endFace(of trace: AASTrace) -> Int32? {
        guard isLoaded, !trace.startsInSolid else { return nil }
        let area = file.areas[Int(trace.lastArea)]
        for offset in 0..<Int(area.faceCount) {
            let number = file.faceIndex[Int(area.firstFace) + offset].magnitude
            let face = file.faces[Int(number)]
            guard face.plane & ~1 == trace.plane & ~1 else { continue }
            let normal = file.planes[Int(face.plane)].normal
            if isInside(face, normal: normal, point: trace.endPosition, epsilon: 0.01) { return Int32(number) }
        }
        return nil
    }

    /// Returns an area's settings and box (`AAS_AreaInfo`).
    ///
    /// - Parameters:
    ///   - area: The area's number.
    ///   - engine: Where an error is printed for a number out of range.
    /// - Returns: The information, or `nil` for a number out of range.
    public func areaInfo(_ area: Int32, engine: some BotLibraryImport) -> AASAreaInfo? {
        guard area > 0, Int(area) < file.areas.count else {
            engine.print(.error, "AAS_AreaInfo: areanum \(area) out of range\n")
            return nil
        }
        let settings = file.areaSettings[Int(area)]
        let shape = file.areas[Int(area)]
        return AASAreaInfo(
            contents: settings.contents, flags: settings.flags, presence: settings.presence,
            cluster: settings.cluster, mins: shape.mins, maxs: shape.maxs, center: shape.center)
    }

    /// Returns a plane (`AAS_PlaneFromNum`).
    ///
    /// - Parameter number: The plane's number.
    /// - Returns: The plane, or `nil` when no file is loaded.
    public func plane(_ number: Int32) -> AASPlane? { isLoaded ? file.planes[Int(number)] : nil }
}
