// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_file.c (`AAS_LoadAASLump`'s records, `AAS_SwapAASData`, `AAS_DData`)

import Quake3Foundation

extension AASFile {
    /// Stores a lump's records, decoded from its bytes (`AAS_LoadAASLump` and `AAS_SwapAASData`).
    ///
    /// The number of records is `length / recordSize`, as id's division gives it. Bytes the file didn't have read
    /// as zero, because id read the lump into cleared memory.
    ///
    /// - Parameters:
    ///   - lump: The lump.
    ///   - bytes: The bytes read, at most `length` of them.
    ///   - length: The lump's length in the header.
    mutating func store(_ lump: AASFileLump, bytes: [UInt8], length: Int) {
        let count = max(0, length) / lump.recordSize
        var decoder = LumpDecoder(bytes: bytes)
        func records<Record>(_ decode: (inout LumpDecoder) -> Record) -> [Record] {
            (0..<count).map { _ in decode(&decoder) }
        }
        switch lump {
        case .boundingBoxes:
            boundingBoxes = records {
                AASBoundingBox(
                    presence: AASPresence(rawValue: $0.integer()), flags: $0.integer(), mins: $0.vector(),
                    maxs: $0.vector())
            }
        case .vertexes: vertexes = records { $0.vector() }
        case .planes: planes = records { AASPlane(normal: $0.vector(), distance: $0.float(), type: $0.integer()) }
        case .edges: edges = records { AASEdge(start: $0.integer(), end: $0.integer()) }
        case .edgeIndex: edgeIndex = records { $0.integer() }
        case .faces:
            faces = records {
                AASFace(
                    plane: $0.integer(), flags: AASFaceFlags(rawValue: $0.integer()), edgeCount: $0.integer(),
                    firstEdge: $0.integer(), frontArea: $0.integer(), backArea: $0.integer())
            }
        case .faceIndex: faceIndex = records { $0.integer() }
        case .areas:
            areas = records {
                AASArea(
                    number: $0.integer(), faceCount: $0.integer(), firstFace: $0.integer(), mins: $0.vector(),
                    maxs: $0.vector(), center: $0.vector())
            }
        case .areaSettings:
            areaSettings = records {
                AASAreaSettings(
                    contents: AASAreaContents(rawValue: $0.integer()),
                    flags: AASAreaFlags(rawValue: $0.integer()), presence: AASPresence(rawValue: $0.integer()),
                    cluster: $0.integer(), clusterAreaNumber: $0.integer(), reachableAreaCount: $0.integer(),
                    firstReachableArea: $0.integer())
            }
        case .reachabilities: reachabilities = records(Self.reachability)
        case .nodes: nodes = records { AASNode(plane: $0.integer(), front: $0.integer(), back: $0.integer()) }
        case .portals:
            portals = records {
                AASPortal(
                    area: $0.integer(), frontCluster: $0.integer(), backCluster: $0.integer(),
                    frontClusterAreaNumber: $0.integer(), backClusterAreaNumber: $0.integer())
            }
        case .portalIndex: portalIndex = records { $0.integer() }
        case .clusters:
            clusters = records {
                AASCluster(
                    areaCount: $0.integer(), reachabilityAreaCount: $0.integer(), portalCount: $0.integer(),
                    firstPortal: $0.integer())
            }
        }
    }

    /// Returns the next reachability: three numbers, two points, the travel type, then the travel time and two
    /// bytes of padding.
    ///
    /// - Parameter decoder: The lump's bytes, at the record.
    /// - Returns: The reachability.
    private static func reachability(_ decoder: inout LumpDecoder) -> AASReachability {
        let record = AASReachability(
            area: decoder.integer(), face: decoder.integer(), edge: decoder.integer(),
            start: decoder.vector(), end: decoder.vector(), travelType: decoder.integer(),
            travelTime: decoder.shortInteger())
        decoder.skip(2)
        return record
    }

    /// Returns a version 5 header with its scrambling undone (`AAS_DData`).
    ///
    /// The compiler changed every byte after the first eight by its place among them: the byte at `i` is exclusive
    /// or'd with the low byte of `i * 119`. Doing it again undoes it.
    ///
    /// ```swift
    /// let plain = AASFile.unscrambled(AASFile.unscrambled(header))  // header
    /// ```
    ///
    /// - Parameter header: The header's bytes.
    /// - Returns: The header with its bytes from the ninth on changed back.
    static func unscrambled(_ header: [UInt8]) -> [UInt8] {
        header.enumerated().map { index, byte in
            index < 8 ? byte : byte ^ UInt8(truncatingIfNeeded: (index - 8) &* 119)
        }
    }
}

/// A reader of a lump's little-endian records that reads zeros past the bytes it has.
///
/// id read each lump into cleared memory one byte longer than the lump, so a lump the file cut short reads as
/// zeros where its bytes are missing.
///
/// ```swift
/// var decoder = LumpDecoder(bytes: bytes)
/// let area = decoder.integer()
/// ```
struct LumpDecoder {
    /// The bytes read from the file.
    private let bytes: [UInt8]

    /// The offset of the next byte to read.
    private var position = 0

    /// Creates a reader at the start of a lump.
    ///
    /// - Parameter bytes: The lump's bytes.
    init(bytes: [UInt8]) { self.bytes = bytes }

    /// Returns the next byte, or 0 past the end, and moves on.
    ///
    /// - Returns: The byte.
    private mutating func byte() -> UInt8 {
        defer { position += 1 }
        return position < bytes.count ? bytes[position] : 0
    }

    /// Returns the next little-endian 32-bit unsigned value, and moves on.
    ///
    /// - Returns: The value.
    private mutating func word() -> UInt32 {
        (0..<4).reduce(0) { value, shift in value | UInt32(byte()) << (shift * 8) }
    }

    /// Returns the next 32-bit integer, and moves on.
    ///
    /// - Returns: The integer.
    mutating func integer() -> Int32 { Int32(bitPattern: word()) }

    /// Returns the next 16-bit unsigned integer, and moves on.
    ///
    /// - Returns: The integer.
    mutating func shortInteger() -> UInt16 { UInt16(byte()) | UInt16(byte()) << 8 }

    /// Returns the next 32-bit float, and moves on.
    ///
    /// - Returns: The float, bit for bit.
    mutating func float() -> Float { Float(bitPattern: word()) }

    /// Returns the next three floats as a vector, and moves on.
    ///
    /// - Returns: The vector.
    mutating func vector() -> Vector3 {
        let x = float()
        let y = float()
        return Vector3(x, y, float())
    }

    /// Moves past bytes without reading them.
    ///
    /// - Parameter count: The number of bytes.
    mutating func skip(_ count: Int) { position += count }
}
