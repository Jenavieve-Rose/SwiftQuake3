// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/aasfile.h (`aas_header_t`, `AASLUMP_*`), botlib/be_aas_def.h (the file's part of `aas_t`)

public import Quake3Foundation

/// A map's area awareness file, as loaded: the areas, their shape, the tree that finds them, and how bots move
/// between them (`.aas`, `aasfile.h`).
///
/// The map compiler `bspc` writes one file for each map, `maps/<name>.aas`, of a header and fourteen lumps
/// (``AASFileLump``). ``AASWorld/loadMap(_:mapChecksum:maximumLinks:files:engine:)`` reads it; the arrays here
/// keep the records in the file's order, so that the records' numbers, which refer to each other, are indexes.
/// Every array but the indexes starts with a record that nothing uses: area 0, face 0 and node 0 stand for
/// "none" or solid.
///
/// ```swift
/// let area = world.file.areas[Int(areaNumber)]
/// let settings = world.file.areaSettings[Int(areaNumber)]
/// ```
public struct AASFile: Sendable, Equatable {
    /// The identifier at the start of every file, the bytes `EAAS` (`AASID`).
    static let identifier = Int32(bitPattern: 0x5341_4145)

    /// The version the library writes, whose header is scrambled (`AASVERSION`).
    static let version: Int32 = 5

    /// The older version the library still reads, whose header is plain (`AASVERSION_OLD`).
    static let oldVersion: Int32 = 4

    /// The size of the header in bytes: identifier, version, checksum and a directory entry for each lump.
    static let headerSize = 12 + AASFileLump.allCases.count * 8

    /// The boxes a player can have (`bboxes`).
    public internal(set) var boundingBoxes: [AASBoundingBox] = []

    /// The corners of the faces (`vertexes`).
    public internal(set) var vertexes: [Vector3] = []

    /// The planes, in pairs facing each other (`planes`).
    public internal(set) var planes: [AASPlane] = []

    /// The edges between vertexes (`edges`).
    public internal(set) var edges: [AASEdge] = []

    /// The edges round each face, negative for an edge that runs backwards (`edgeindex`).
    public internal(set) var edgeIndex: [Int32] = []

    /// The faces (`faces`).
    public internal(set) var faces: [AASFace] = []

    /// The faces round each area, negative for a face the area is behind (`faceindex`).
    public internal(set) var faceIndex: [Int32] = []

    /// The areas, area 0 unused (`areas`).
    public internal(set) var areas: [AASArea] = []

    /// Each area's settings, in the order of ``areas`` (`areasettings`).
    public internal(set) var areaSettings: [AASAreaSettings] = []

    /// The ways between areas (`reachability`).
    public internal(set) var reachabilities: [AASReachability] = []

    /// The tree that finds the area round a point, node 0 standing for solid and node 1 the root (`nodes`).
    public internal(set) var nodes: [AASNode] = []

    /// The portals between clusters (`portals`).
    public internal(set) var portals: [AASPortal] = []

    /// The portals round each cluster (`portalindex`).
    public internal(set) var portalIndex: [Int32] = []

    /// The clusters (`clusters`).
    public internal(set) var clusters: [AASCluster] = []

    /// Returns the number of records a lump holds.
    ///
    /// ```swift
    /// world.file.count(of: .areas)  // 1715 on q3dm1
    /// ```
    ///
    /// - Parameter lump: The lump.
    /// - Returns: The number of records.
    public func count(of lump: AASFileLump) -> Int {
        switch lump {
        case .boundingBoxes: boundingBoxes.count
        case .vertexes: vertexes.count
        case .planes: planes.count
        case .edges: edges.count
        case .edgeIndex: edgeIndex.count
        case .faces: faces.count
        case .faceIndex: faceIndex.count
        case .areas: areas.count
        case .areaSettings: areaSettings.count
        case .reachabilities: reachabilities.count
        case .nodes: nodes.count
        case .portals: portals.count
        case .portalIndex: portalIndex.count
        case .clusters: clusters.count
        }
    }
}

/// A section of an area awareness file, in the order of the header's directory (`AASLUMP_*`, `aasfile.h`).
///
/// Each lump is an array of records of one size (``recordSize``); its directory entry gives its offset and its
/// length in bytes, and the number of records is the length divided by the size, any bytes left over ignored.
///
/// ```swift
/// for lump in AASFileLump.allCases { print(lump, world.file.count(of: lump)) }
/// ```
public enum AASFileLump: Int, Sendable, CaseIterable {
    /// The players' boxes (`AASLUMP_BBOXES`).
    case boundingBoxes

    /// The vertexes (`AASLUMP_VERTEXES`).
    case vertexes

    /// The planes (`AASLUMP_PLANES`).
    case planes

    /// The edges (`AASLUMP_EDGES`).
    case edges

    /// The edge index (`AASLUMP_EDGEINDEX`).
    case edgeIndex

    /// The faces (`AASLUMP_FACES`).
    case faces

    /// The face index (`AASLUMP_FACEINDEX`).
    case faceIndex

    /// The areas (`AASLUMP_AREAS`).
    case areas

    /// The areas' settings (`AASLUMP_AREASETTINGS`).
    case areaSettings

    /// The reachabilities (`AASLUMP_REACHABILITY`).
    case reachabilities

    /// The tree's nodes (`AASLUMP_NODES`).
    case nodes

    /// The cluster portals (`AASLUMP_PORTALS`).
    case portals

    /// The portal index (`AASLUMP_PORTALINDEX`).
    case portalIndex

    /// The clusters (`AASLUMP_CLUSTERS`).
    case clusters

    /// The size in bytes of one of the lump's records, as `sizeof` gives it for id's structure.
    ///
    /// A reachability is 44 bytes, its 16-bit travel time padded to four.
    public var recordSize: Int {
        switch self {
        case .boundingBoxes: 32
        case .vertexes: 12
        case .planes: 20
        case .edges: 8
        case .edgeIndex, .faceIndex, .portalIndex: 4
        case .faces: 24
        case .areas: 48
        case .areaSettings: 28
        case .reachabilities: 44
        case .nodes: 12
        case .portals: 20
        case .clusters: 16
        }
    }
}
