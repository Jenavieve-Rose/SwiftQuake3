// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_AreaReachability`, `AAS_AreaCrouch`, `AAS_AreaSwim`, `AAS_AreaLiquid`,
// `AAS_AreaLava`, `AAS_AreaSlime`, `AAS_AreaGrounded`, `AAS_AreaLadder`, `AAS_AreaJumpPad`, `AAS_AreaTeleporter`,
// `AAS_AreaClusterPortal`, `AAS_AreaDoNotEnter`, `AAS_FaceArea`, `AAS_AreaVolume`, `AAS_AreaGroundFaceArea`,
// `AAS_FaceCenter`, `AAS_FallDamageDistance`, `AAS_FallDelta`, `AAS_MaxJumpHeight`, `AAS_MaxJumpDistance`,
// `AAS_BarrierJumpTravelTime`), botlib/be_aas_sample.c (`AAS_PointReachabilityAreaIndex`)

public import Quake3Foundation

extension AASWorld {
    /// Returns the number of reachabilities that leave an area (`AAS_AreaReachability`).
    ///
    /// ```swift
    /// if world.reachabilityCount(ofArea: area, engine: engine) > 0 { routeFrom(area) }
    /// ```
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - engine: Where an area out of range is printed, as id's `AAS_Error` printed it.
    /// - Returns: The count, 0 for an area out of range.
    public func reachabilityCount(ofArea area: Int32, engine: some BotLibraryImport) -> Int32 {
        guard area >= 0, Int(area) < file.areaSettings.count else {
            engine.print(.fatal, "AAS_AreaReachability: areanum \(area) out of range")
            return 0
        }
        return file.areaSettings[Int(area)].reachableAreaCount
    }

    /// Returns `true` if a player can only crouch in an area; otherwise, `false` (`AAS_AreaCrouch`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether only crouching fits in the area.
    public func isCrouchArea(_ area: Int32) -> Bool { !file.areaSettings[Int(area)].presence.contains(.normal) }

    /// Returns `true` if a player can swim in an area, that is it holds a liquid; otherwise, `false`
    /// (`AAS_AreaSwim`, `AAS_AreaLiquid`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area holds a liquid.
    public func isSwimArea(_ area: Int32) -> Bool { file.areaSettings[Int(area)].flags.contains(.liquid) }

    /// Returns `true` if an area holds lava; otherwise, `false` (`AAS_AreaLava`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area holds lava.
    public func isLavaArea(_ area: Int32) -> Bool { file.areaSettings[Int(area)].contents.contains(.lava) }

    /// Returns `true` if an area holds slime; otherwise, `false` (`AAS_AreaSlime`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area holds slime.
    public func isSlimeArea(_ area: Int32) -> Bool { file.areaSettings[Int(area)].contents.contains(.slime) }

    /// Returns `true` if an area has ground faces; otherwise, `false` (`AAS_AreaGrounded`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area has ground faces.
    public func isGroundedArea(_ area: Int32) -> Bool { file.areaSettings[Int(area)].flags.contains(.grounded) }

    /// Returns `true` if an area has ladder faces; otherwise, `false` (`AAS_AreaLadder`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area has ladder faces.
    public func isLadderArea(_ area: Int32) -> Bool { file.areaSettings[Int(area)].flags.contains(.ladder) }

    /// Returns `true` if an area holds a jump pad; otherwise, `false` (`AAS_AreaJumpPad`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area holds a jump pad.
    public func isJumpPadArea(_ area: Int32) -> Bool { file.areaSettings[Int(area)].contents.contains(.jumpPad) }

    /// Returns `true` if an area holds a teleporter; otherwise, `false` (`AAS_AreaTeleporter`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area holds a teleporter.
    public func isTeleporterArea(_ area: Int32) -> Bool {
        file.areaSettings[Int(area)].contents.contains(.teleporter)
    }

    /// Returns `true` if an area is a cluster portal; otherwise, `false` (`AAS_AreaClusterPortal`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether the area is a cluster portal.
    public func isClusterPortalArea(_ area: Int32) -> Bool {
        file.areaSettings[Int(area)].contents.contains(.clusterPortal)
    }

    /// Returns `true` if bots should not enter an area; otherwise, `false` (`AAS_AreaDoNotEnter`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Whether bots should keep out of the area.
    public func isDoNotEnterArea(_ area: Int32) -> Bool {
        file.areaSettings[Int(area)].contents.contains(.doNotEnter)
    }

    /// Returns the surface area of a face: a fan of triangles from its first edge's vertex (`AAS_FaceArea`).
    ///
    /// Each triangle's half cross product length is added to a single-precision total in double, as id's `0.5 *`
    /// made it.
    ///
    /// - Parameter face: The face, which must exist.
    /// - Returns: The surface area in square units.
    public func surfaceArea(ofFace face: AASFace) -> Float {
        guard face.edgeCount > 0 else { return 0 }
        let pivot = edgeVertex(file.edgeIndex[Int(face.firstEdge)], second: false)
        var total: Float = 0
        for offset in Int32(1)..<max(1, face.edgeCount - 1) {
            let number = file.edgeIndex[Int(face.firstEdge + offset)]
            let first = edgeVertex(number, second: false) - pivot
            let second = edgeVertex(number, second: true) - pivot
            total = Float(Double(total) + 0.5 * Double(first.cross(second).length))
        }
        return total
    }

    /// Returns one end of an edge as a face's edge index names it, the edge turned round when the number is below 0.
    ///
    /// - Parameters:
    ///   - number: The edge's number in the face's list, below 0 for the edge turned round.
    ///   - second: Whether the end wanted is the second (`v[!side]`) rather than the first (`v[side]`).
    /// - Returns: The vertex.
    private func edgeVertex(_ number: Int32, second: Bool) -> Vector3 {
        let edge = file.edges[Int(abs(number))]
        return file.vertexes[Int((number < 0) != second ? edge.end : edge.start)]
    }

    /// Returns the volume of an area: tetrahedrons from one corner to each face (`AAS_AreaVolume`).
    ///
    /// An area without faces, as in the optimised files the game ships, has no volume; id's code read a face
    /// index past its list then.
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: The volume in cubic units.
    public func volume(ofArea area: Int32) -> Float {
        let record = file.areas[Int(area)]
        guard record.faceCount > 0 else { return 0 }
        let firstFace = file.faces[Int(abs(file.faceIndex[Int(record.firstFace)]))]
        let corner = file.vertexes[Int(file.edges[Int(abs(file.edgeIndex[Int(firstFace.firstEdge)]))].start)]
        var volume: Float = 0
        for offset in 0..<record.faceCount {
            let face = file.faces[Int(abs(file.faceIndex[Int(record.firstFace + offset)]))]
            let side: Int32 = face.backArea != area ? 1 : 0
            let plane = file.planes[Int(face.plane ^ side)]
            let distance = -(corner.dot(plane.normal) - plane.distance)
            volume += distance * surfaceArea(ofFace: face)
        }
        return volume / 3
    }

    /// Returns the total surface area of an area's ground faces (`AAS_AreaGroundFaceArea`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: The surface area in square units, 0 for an area without faces.
    public func groundSurfaceArea(ofArea area: Int32) -> Float {
        let record = file.areas[Int(area)]
        var total: Float = 0
        for offset in 0..<max(0, record.faceCount) {
            let face = file.faces[Int(abs(file.faceIndex[Int(record.firstFace + offset)]))]
            if face.flags.contains(.ground) { total += surfaceArea(ofFace: face) }
        }
        return total
    }

    /// Returns the mean of the ends of a face's edges (`AAS_FaceCenter`).
    ///
    /// - Parameter face: The face's number, which must exist.
    /// - Returns: The centre.
    public func centre(ofFace face: Int32) -> Vector3 {
        let record = file.faces[Int(face)]
        var centre = Vector3.zero
        for offset in 0..<max(0, record.edgeCount) {
            let edge = file.edges[Int(abs(file.edgeIndex[Int(record.firstEdge + offset)]))]
            centre += file.vertexes[Int(edge.start)]
            centre += file.vertexes[Int(edge.end)]
        }
        return centre * Float(0.5 / Double(record.edgeCount))
    }

    /// Returns how far a player can fall before being hurt (`AAS_FallDamageDistance`).
    ///
    /// - Returns: The height in units, cut to a whole number.
    public func fallDamageDistance() -> Int32 {
        let largestSpeed = Float(Double(30 * 10_000).squareRoot())
        let gravity = settings.gravity
        let time = largestSpeed / gravity
        let height = 0.5 * Double(gravity) * Double(time) * Double(time)
        return height.isFinite && abs(height) < 2_147_483_648 ? Int32(height) : 0
    }

    /// Returns the damage measure of a fall: the square of the landing speed over 10,000 (`AAS_FallDelta`).
    ///
    /// - Parameter distance: The height fallen, either sign.
    /// - Returns: The measure, which the movement code compares with ``AASSettings/fallDelta5`` and
    ///   ``AASSettings/fallDelta10``.
    public func fallDelta(_ distance: Float) -> Float {
        let gravity = settings.gravity
        let time = Float((abs(Double(distance)) * 2 / Double(gravity)).squareRoot())
        let delta = time * gravity
        return Float(Double(delta * delta) * 0.0001)
    }

    /// Returns how high a player rises with an upward speed (`AAS_MaxJumpHeight`).
    ///
    /// - Parameter jumpVelocity: The upward speed in units a second.
    /// - Returns: The height in units.
    public func maximumJumpHeight(_ jumpVelocity: Float) -> Float {
        let gravity = settings.gravity
        let rise = Double(jumpVelocity / gravity)
        return Float(0.5 * Double(gravity) * rise * rise)
    }

    /// Returns how far a player can travel across a jump that falls the largest fall allowed
    /// (`AAS_MaxJumpDistance`).
    ///
    /// - Parameter jumpVelocity: The upward speed in units a second.
    /// - Returns: The distance in units.
    public func maximumJumpDistance(_ jumpVelocity: Float) -> Float {
        let gravity = settings.gravity
        let fall = Float((Double(settings.maximumJumpFallHeight) / (0.5 * Double(gravity))).squareRoot())
        return settings.maximumVelocity * (fall + jumpVelocity / gravity)
    }

    /// Returns the travel time of a barrier jump: the time to rise at the jump speed (`AAS_BarrierJumpTravelTime`).
    ///
    /// - Returns: The time in hundredths of a second, kept in 16 bits.
    public func barrierJumpTravelTime() -> UInt16 {
        let time = Double(settings.jumpVelocity) / (Double(settings.gravity) * 0.1)
        return UInt16(truncatingIfNeeded: time.isFinite && abs(time) < 2_147_483_648 ? Int32(time) : 0)
    }

    /// Returns the place of a point's area in a list of every cluster's reachability areas, one cluster after
    /// another, or the length of that list (`AAS_PointReachabilityAreaIndex`).
    ///
    /// For a portal area id's code meant the portal's number in its front cluster, but read past the start of the
    /// portals; the port takes the front cluster's number (see `Reference/DIFFERENCES.md`).
    ///
    /// ```swift
    /// let count = world.reachabilityAreaIndex(at: nil, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - origin: The point, or `nil` for the length of the list.
    ///   - engine: Where errors are printed.
    /// - Returns: The place, 0 when routing isn't made or the point is in no area with reachabilities.
    public func reachabilityAreaIndex(at origin: Vector3?, engine: some BotLibraryImport) -> Int32 {
        guard isInitialized else { return 0 }
        guard let origin else { return file.clusters.reduce(0) { $0 &+ $1.reachabilityAreaCount } }
        let area = areaNumber(at: origin, engine: engine)
        guard area != 0, reachabilityCount(ofArea: area, engine: engine) != 0 else { return 0 }
        var cluster = file.areaSettings[Int(area)].cluster
        var number = file.areaSettings[Int(area)].clusterAreaNumber
        if cluster < 0 {
            let portal = file.portals[Int(-cluster)]
            cluster = portal.frontCluster
            number = portal.frontClusterAreaNumber
        }
        return file.clusters.prefix(Int(cluster)).reduce(number) { $0 &+ $1.reachabilityAreaCount }
    }
}
