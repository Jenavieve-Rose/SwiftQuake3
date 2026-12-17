// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_cluster.c (`AAS_FindPossiblePortals`, `AAS_CheckAreaForPossiblePortals`,
// `AAS_GetAdjacentAreasWithLessPresenceTypes_r`, `AAS_ConnectedAreas`, `AAS_ConnectedAreas_r`)

import Quake3Foundation

extension AASWorld {
    /// The most areas one possible portal may be made of (`MAX_PORTALAREAS`).
    static let maximumPortalAreas = 1024

    /// Marks as cluster and route portals every group of areas that could close a cluster, and prints how many
    /// areas that made (`AAS_FindPossiblePortals`).
    ///
    /// - Parameter engine: Where the count is printed and errors are reported.
    mutating func findPossiblePortals(engine: some BotLibraryImport) {
        var count = 0
        for area in Int32(1)..<Int32(max(1, file.areaSettings.count)) {
            count += markPossiblePortal(area, engine: engine)
        }
        engine.print(.message, "\r\(Self.padded(count)) possible portal areas\n")
    }

    /// Marks a grounded area, with the neighbours that allow fewer presence types, as a portal when its open
    /// faces lie on two planes only; returns the number of areas marked (`AAS_CheckAreaForPossiblePortals`).
    ///
    /// The group's open faces that don't lead to one another must lie on two planes, front and back, every area
    /// of the group must have faces on both, no face may lead into a portal, the areas beyond each plane must
    /// be joined to one another, and no front face may share an edge with a back face.
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - engine: Where errors are reported.
    /// - Returns: The number of areas marked, or 0.
    private mutating func markPossiblePortal(_ area: Int32, engine: some BotLibraryImport) -> Int {
        let settings = file.areaSettings[Int(area)]
        if settings.contents.contains(.clusterPortal) || !settings.flags.contains(.grounded) { return 0 }
        var group: [Int32] = []
        lessPresentNeighbours(of: area, into: &group, engine: engine)
        var sides: [(plane: Int32, faces: [Int32], areas: [Int32])] = [(-1, [], []), (-1, [], [])]
        var faceCounts = Array(repeating: (front: 0, back: 0), count: group.count)
        for (index, member) in group.enumerated() {
            let record = file.areas[Int(member)]
            for offset in 0..<max(0, record.faceCount) {
                let number = abs(file.faceIndex[Int(record.firstFace + offset)])
                let face = file.faces[Int(number)]
                if face.flags.contains(.solid) { continue }
                let shared = group.indices.contains {
                    $0 != index && (face.frontArea == group[$0] || face.backArea == group[$0])
                }
                if shared { continue }
                let other = face.frontArea == member ? face.backArea : face.frontArea
                if file.areaSettings[Int(other)].contents.contains(.clusterPortal) { return 0 }
                let plane = face.plane & ~1
                let side: Int
                if sides[0].plane < 0 || plane == sides[0].plane {
                    side = 0
                    faceCounts[index].front += 1
                } else if sides[1].plane < 0 || plane == sides[1].plane {
                    side = 1
                    faceCounts[index].back += 1
                } else {
                    return 0
                }
                sides[side].plane = plane
                sides[side].faces.append(number)
                if !sides[side].areas.contains(other) { sides[side].areas.append(other) }
            }
        }
        if faceCounts.contains(where: { $0.front == 0 || $0.back == 0 }) { return 0 }
        guard areConnected(sides[0].areas), areConnected(sides[1].areas) else { return 0 }
        let backEdges = Set(sides[1].faces.flatMap { signedEdges(ofFace: file.faces[Int($0)]).map { abs($0) } })
        for face in sides[0].faces
        where signedEdges(ofFace: file.faces[Int(face)]).contains(where: { backEdges.contains(abs($0)) }) {
            return 0
        }
        for member in group {
            file.areaSettings[Int(member)].contents.formUnion([.clusterPortal, .routePortal])
        }
        return group.count
    }

    /// Adds an area to a group, then, depth first, each neighbour through an open face whose presence types are
    /// a smaller set (`AAS_GetAdjacentAreasWithLessPresenceTypes_r`).
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - group: The group, which gains the area and its neighbours.
    ///   - engine: Where a full group is reported.
    private func lessPresentNeighbours(of area: Int32, into group: inout [Int32], engine: some BotLibraryImport) {
        group.append(area)
        let record = file.areas[Int(area)]
        let presence = file.areaSettings[Int(area)].presence.rawValue
        for offset in 0..<max(0, record.faceCount) {
            let face = file.faces[Int(abs(file.faceIndex[Int(record.firstFace + offset)]))]
            if face.flags.contains(.solid) { continue }
            let other = face.frontArea != area ? face.frontArea : face.backArea
            let otherPresence = file.areaSettings[Int(other)].presence.rawValue
            guard presence & ~otherPresence != 0, otherPresence & ~presence == 0, !group.contains(other) else {
                continue
            }
            if group.count >= Self.maximumPortalAreas {
                engine.print(.fatal, "MAX_PORTALAREAS")
                return
            }
            lessPresentNeighbours(of: other, into: &group, engine: engine)
        }
    }

    /// Returns `true` if the areas are joined to one another through open faces between them; otherwise,
    /// `false` (`AAS_ConnectedAreas`).
    ///
    /// No areas are not joined; one area is.
    ///
    /// - Parameter areas: The areas.
    /// - Returns: Whether they are joined.
    private func areConnected(_ areas: [Int32]) -> Bool {
        if areas.isEmpty { return false }
        if areas.count == 1 { return true }
        var connected = Array(repeating: false, count: areas.count)
        markConnected(areas, &connected, from: 0)
        return !connected.contains(false)
    }

    /// Marks an area of a list joined, then each area of the list beyond its open faces (`AAS_ConnectedAreas_r`).
    ///
    /// - Parameters:
    ///   - areas: The areas.
    ///   - connected: Whether each is joined yet.
    ///   - index: The area's index in `areas`.
    private func markConnected(_ areas: [Int32], _ connected: inout [Bool], from index: Int) {
        connected[index] = true
        let record = file.areas[Int(areas[index])]
        for offset in 0..<max(0, record.faceCount) {
            let face = file.faces[Int(abs(file.faceIndex[Int(record.firstFace + offset)]))]
            if face.flags.contains(.solid) { continue }
            let other = face.frontArea != areas[index] ? face.frontArea : face.backArea
            guard let next = areas.firstIndex(of: other), !connected[next] else { continue }
            markConnected(areas, &connected, from: next)
        }
    }
}
