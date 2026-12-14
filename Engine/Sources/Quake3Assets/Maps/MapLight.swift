// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A square image of the light on a map's surfaces (`LUMP_LIGHTMAPS`, `qfiles.h`).
///
/// ``MapVertex/lightmapCoordinates`` are positions in it. The light is stored dark, so that it can be brightened
/// for display by the renderer.
///
/// ```swift
/// let red = lightmap.pixels[(row * Lightmap.side + column) * 3]
/// ```
public struct Lightmap: Equatable, Sendable {
    /// The number of pixels along each side (`LIGHTMAP_WIDTH`, `LIGHTMAP_HEIGHT`).
    public static let side = 128

    /// The size of a lightmap in bytes.
    static let byteCount = side * side * 3

    /// The pixels in rows, each as red, green and blue.
    public let pixels: [UInt8]

    /// Reads a lightmap from its lump.
    ///
    /// - Parameter reader: The reader at the lightmap, which is consumed.
    /// - Throws: `MalformedDataError` when the lightmap is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        pixels = try reader.readBytes(Self.byteCount)
    }
}

/// The light in the air at regular points of a map, which lights things that move (`R_LoadLightGrid`,
/// `tr_bsp.c`).
///
/// Points lie at ``origin`` + index × ``cellSize``, with x counting fastest, then y, then z. Each has eight
/// bytes in ``samples``: the red, green and blue of the light from all sides, the same of the light from one
/// direction, and that direction as two angles, the one from the z axis first, where 256 is a full turn.
///
/// ```swift
/// let point = (z * grid.size.y + y) * grid.size.x + x
/// let ambientRed = grid.samples[point * LightGrid.sampleSize]
/// ```
public struct LightGrid: Equatable, Sendable {
    /// The size of one point's light in bytes.
    public static let sampleSize = 8

    /// The distance between points where the world doesn't say otherwise, in world units.
    static let defaultCellSize = Vector3(64, 64, 128)

    /// The position of the first point, in world units.
    public let origin: Vector3

    /// The distance between points along each axis, in world units.
    public let cellSize: Vector3

    /// The number of points along each axis.
    public let size: SIMD3<Int>

    /// The light, ``sampleSize`` bytes for each point.
    public let samples: [UInt8]

    /// Creates the grid that fits a world.
    ///
    /// The result is `nil` when the lump's size isn't the one the world's box calls for. The map then has no light
    /// grid.
    ///
    /// - Parameters:
    ///   - samples: The whole lump.
    ///   - world: The box round model 0.
    ///   - cellSize: The distance between points.
    init?(samples: [UInt8], world: Bounds, cellSize: Vector3) {
        let low = world.minimum / cellSize
        let high = world.maximum / cellSize
        origin = cellSize * low.rounded(.up)
        // id's sums in the same order, because a float's last bit can decide the count.
        let counts = (cellSize * high.rounded(.down) - origin) / cellSize + 1
        // Bad boxes and cell sizes give infinities and negative counts. No real grid has this many points.
        let limit = Float(samples.count + 1)
        guard (0..<3).allSatisfy({ counts[$0] >= 1 && counts[$0] <= limit }) else { return nil }
        size = SIMD3(Int(counts.x), Int(counts.y), Int(counts.z))
        let layer = size.x.multipliedReportingOverflow(by: size.y)
        let points = layer.partialValue.multipliedReportingOverflow(by: size.z)
        guard !layer.overflow, !points.overflow, samples.count.isMultiple(of: Self.sampleSize),
            points.partialValue == samples.count / Self.sampleSize
        else { return nil }
        self.cellSize = cellSize
        self.samples = samples
    }

    /// Returns the distance between grid points that a map's world asks for (`R_LoadEntities`, `tr_bsp.c`).
    ///
    /// The world's `gridsize` holds up to three numbers. Those that are missing keep id's defaults.
    ///
    /// - Parameter world: The map's first entity, or `nil` when it has none.
    /// - Returns: The distance along each axis.
    static func cellSize(for world: MapEntity?) -> Vector3 {
        var cellSize = defaultCellSize
        // id goes through every pair, so the last one counts.
        for pair in world?.pairs ?? [] where pair.key.matchesIgnoringCase("gridsize") {
            var tokenizer = ScriptTokenizer(pair.value)
            for axis in 0..<3 {
                guard let word = tokenizer.next(), word.startsWithNumber else { break }
                cellSize[axis] = word.floatPrefix
            }
        }
        return cellSize
    }
}

extension String {
    /// A Boolean value that indicates whether `sscanf` would find a number at the front of the text.
    fileprivate var startsWithNumber: Bool {
        let unsigned = gameBytes.drop { $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "+") }
        let digits = unsigned.drop { $0 == UInt8(ascii: ".") }
        return digits.first.map { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) } ?? false
    }
}

/// Which groups of a map's leafs can see each other (`dvis_t`, the visibility lump).
///
/// The map compiler works it out. ``MapLeaf/cluster`` names a leaf's group. A map without this lump, or a place
/// outside every group, sees everything.
///
/// ```swift
/// for leaf in map.leafs where map.visibility.canSee(leaf.cluster, from: eyeCluster) { mark(leaf) }
/// ```
public struct MapVisibility: Equatable, Sendable {
    /// The number of groups, 0 when the map has no visibility.
    public let clusterCount: Int

    /// The size of one group's row of bits, in bytes.
    public let bytesPerCluster: Int

    /// A row for each group, with a bit for each group it can see, the lowest bit of a byte first.
    public let bits: [UInt8]

    /// Reads the visibility lump.
    ///
    /// - Parameter reader: The reader at the lump, which is consumed.
    /// - Throws: `MalformedDataError` when the rows don't fit in the lump or a row is too short for the groups.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        guard !reader.isAtEnd else {
            (clusterCount, bytesPerCluster, bits) = (0, 0, [])
            return
        }
        let start = reader
        clusterCount = Int(try reader.read(Int32.self))
        bytesPerCluster = Int(try reader.read(Int32.self))
        guard clusterCount >= 0, bytesPerCluster >= (clusterCount + 7) / 8,
            clusterCount == 0 || bytesPerCluster <= reader.remaining / clusterCount
        else {
            throw start.malformed(
                "\(clusterCount) rows of \(bytesPerCluster) bytes don't fit in \(reader.remaining) bytes")
        }
        bits = try reader.readBytes(clusterCount * bytesPerCluster)
    }

    /// Returns `true` if a group can be seen from another; otherwise, `false`.
    ///
    /// ```swift
    /// let isHeard = map.visibility.canSee(speaker.cluster, from: listener.cluster)
    /// ```
    ///
    /// - Parameters:
    ///   - cluster: The group to look for. One the map doesn't have is seen only from where everything is.
    ///   - viewer: The group to look from. One the map doesn't have sees everything.
    /// - Returns: `true` if any part of `cluster` is visible from any part of `viewer`; otherwise, `false`.
    public func canSee(_ cluster: Int, from viewer: Int) -> Bool {
        guard (0..<clusterCount).contains(viewer) else { return true }
        guard (0..<clusterCount).contains(cluster) else { return false }
        return bits[viewer * bytesPerCluster + cluster / 8] & (1 << UInt8(cluster % 8)) != 0
    }
}
