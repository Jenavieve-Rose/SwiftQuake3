// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_file.c (`AAS_WriteAASFile`, `AAS_WriteAASLump`, `AAS_DData`)

import Quake3FileSystem
import Quake3Foundation

extension AASFile {
    /// Returns the file's bytes as id's library wrote them: the header, then every lump in order
    /// (`AAS_WriteAASFile`).
    ///
    /// The header holds the identifier, version 5, the map's checksum, and each lump's offset and length; all
    /// but its first eight bytes are scrambled with `AAS_DData`, which loading undoes. Every number is
    /// little-endian, and a reachability's travel time fills four bytes, as its structure's padding was zero.
    ///
    /// ```swift
    /// let bytes = world.file.encoded(bspChecksum: world.bspChecksum)
    /// ```
    ///
    /// - Parameter bspChecksum: The map's checksum.
    /// - Returns: The file.
    func encoded(bspChecksum: Int32) -> [UInt8] {
        var header = [Self.identifier, Self.version, bspChecksum].flatMap(Self.bytes(of:))
        var body: [UInt8] = []
        for lump in AASFileLump.allCases {
            let start = body.count
            for record in 0..<count(of: lump) { body += words(of: lump, record: record).flatMap(Self.bytes(of:)) }
            header += Self.bytes(of: Int32(Self.headerSize + start)) + Self.bytes(of: Int32(body.count - start))
        }
        for index in 8..<header.count { header[index] ^= UInt8(truncatingIfNeeded: ((index - 8) & 0xFF) &* 119) }
        return header + body
    }

    /// Returns an integer's four bytes, the lowest first.
    ///
    /// - Parameter value: The integer.
    /// - Returns: The bytes.
    private static func bytes(of value: Int32) -> [UInt8] {
        let word = UInt32(bitPattern: value)
        return (0..<4).map { UInt8(truncatingIfNeeded: word >> ($0 * 8)) }
    }

    /// Returns a record's fields as 32-bit integers in the order id's structure has them.
    ///
    /// - Parameters:
    ///   - lump: The lump.
    ///   - record: The record's index.
    /// - Returns: The fields: integers as they are, floats as their bits.
    private func words(of lump: AASFileLump, record: Int) -> [Int32] {
        let vector = { (value: Vector3) in [value.x, value.y, value.z].map { Int32(bitPattern: $0.bitPattern) } }
        switch lump {
        case .boundingBoxes:
            let box = boundingBoxes[record]
            return [box.presence.rawValue, box.flags] + vector(box.mins) + vector(box.maxs)
        case .vertexes: return vector(vertexes[record])
        case .planes:
            let plane = planes[record]
            return vector(plane.normal) + [Int32(bitPattern: plane.distance.bitPattern), plane.type]
        case .edges: return [edges[record].start, edges[record].end]
        case .edgeIndex: return [edgeIndex[record]]
        case .faces:
            let face = faces[record]
            return [face.plane, face.flags.rawValue, face.edgeCount, face.firstEdge, face.frontArea, face.backArea]
        case .faceIndex: return [faceIndex[record]]
        case .areas:
            let area = areas[record]
            return [area.number, area.faceCount, area.firstFace] + vector(area.mins) + vector(area.maxs)
                + vector(area.center)
        case .areaSettings:
            let settings = areaSettings[record]
            return [
                settings.contents.rawValue, settings.flags.rawValue, settings.presence.rawValue, settings.cluster,
                settings.clusterAreaNumber, settings.reachableAreaCount, settings.firstReachableArea,
            ]
        case .reachabilities:
            let reach = reachabilities[record]
            return [reach.area, reach.face, reach.edge] + vector(reach.start) + vector(reach.end)
                + [reach.travelType, Int32(reach.travelTime)]
        case .nodes: return [nodes[record].plane, nodes[record].front, nodes[record].back]
        case .portals:
            let portal = portals[record]
            return [
                portal.area, portal.frontCluster, portal.backCluster, portal.frontClusterAreaNumber,
                portal.backClusterAreaNumber,
            ]
        case .portalIndex: return [portalIndex[record]]
        case .clusters:
            let cluster = clusters[record]
            return [cluster.areaCount, cluster.reachabilityAreaCount, cluster.portalCount, cluster.firstPortal]
        }
    }
}

extension AASWorld {
    /// Writes the map's area awareness file to the folder for saved files; returns `true` if it was written
    /// (`AAS_WriteAASFile`).
    ///
    /// The name is printed first. The file goes through the game's file system, so it lands below the running
    /// game's folder for saved files, never the data folder. With no file system, or when it refuses the path,
    /// id's error is printed.
    ///
    /// - Parameters:
    ///   - name: The file's path, such as `maps/q3dm1.aas`.
    ///   - engine: Where messages are printed.
    /// - Returns: Whether the file was written.
    mutating func writeFile(_ name: String, engine: some BotLibraryImport) -> Bool {
        engine.print(.message, "writing \(name)\n")
        guard let files = construction.files, files.save(file.encoded(bspChecksum: bspChecksum), to: name) else {
            engine.print(.error, "error opening \(name)\n")
            return false
        }
        return true
    }
}
