// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// A small map that tests build and damage, to prove the map decoder without retail files.
///
/// A new builder holds one room: two leafs either side of a plane, a brush, a fog, two lightmaps and one
/// surface of each kind. Each lump is a ``ByteBuilder``'s bytes, in file order, which a test can replace or
/// change before it takes ``contents``.
///
/// ```swift
/// var builder = BSPBuilder()
/// builder.patch(Int32(99), inLump: 3, at: 0)  // The first node's plane doesn't exist.
/// let map = try BSPFile(contents: builder.contents, file: "maps/test.bsp")
/// ```
public struct BSPBuilder: Sendable {
    /// The number of bytes before the first lump: the magic word, the version and the 17 positions.
    public static let headerSize = 144

    /// The first four bytes of the file.
    public var magic = "IBSP"

    /// The version, which is 46 for Quake III Arena.
    public var version: Int32 = 46

    /// The contents of the 17 lumps, in file order.
    public var lumps: [Data]

    /// Creates the map of one room.
    public init() {
        lumps = [
            Self.entities, Self.materials, Self.planes, Self.nodes, Self.leafs, Self.numbers([0, 1, 2, 3]),
            Self.numbers([0]), Self.models, Self.numbers([0, 6, 1]), Self.brushSides, Self.vertices,
            Self.numbers([0, 1, 2, 2, 1, 3, 0, 1, 2]), Self.fogs, Self.surfaces, Self.lightmaps, Self.lightGrid,
            Self.visibility,
        ]
    }

    /// The whole file.
    ///
    /// - Complexity: O(*n*), where *n* is the size of the lumps.
    public var contents: [UInt8] {
        var file = ByteBuilder()
        file.append(text: magic, paddedTo: 4)
        file.append(version)
        for index in lumps.indices {
            file.append(Int32(offset(ofLump: index)))
            file.append(Int32(lumps[index].count))
        }
        for lump in lumps { file.append(bytes: lump) }
        return [UInt8](file.data)
    }

    /// Returns where a lump starts in the file.
    ///
    /// ```swift
    /// let nodes = builder.offset(ofLump: 3)
    /// ```
    ///
    /// - Parameter index: The lump's position in the header, from zero.
    /// - Returns: The offset in bytes.
    public func offset(ofLump index: Int) -> Int {
        Self.headerSize + lumps[..<index].reduce(0) { $0 + $1.count }
    }

    /// Writes a number over four bytes of a lump.
    ///
    /// ```swift
    /// builder.patch(5, inLump: 13, at: 8)  // The first surface is of an unknown kind.
    /// ```
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - lump: The lump's position in the header, from zero.
    ///   - position: The offset of the number in the lump.
    public mutating func patch(_ value: Int32, inLump lump: Int, at position: Int) {
        var bytes = ByteBuilder()
        bytes.append(value)
        lumps[lump].replaceSubrange(position..<(position + 4), with: bytes.data)
    }

    /// Returns a lump of whole numbers.
    ///
    /// ```swift
    /// builder.lumps[6] = BSPBuilder.numbers([0])
    /// ```
    ///
    /// - Parameter values: The numbers.
    /// - Returns: The lump's contents.
    public static func numbers(_ values: [Int32]) -> Data {
        var lump = ByteBuilder()
        for value in values { lump.append(value) }
        return lump.data
    }

    /// The text of three entities, with a zero byte at its end.
    private static let entities = Data(
        ("{\n\"classname\" \"worldspawn\"\n\"message\" \"One room\"\n\"gridsize\" \"64 64 128\"\n}\n"
            + "{\n\"classname\" \"info_player_start\"\n\"origin\" \"0 0 24\"\n}\n"
            + "{\n\"classname\" \"target_speaker\"\n\"NOISE\" \"sound/hum\"\n\"model2\" \"models/lamp.md3\"\n}\n\0")
            .utf8)

    /// Three materials: a wall, a fog and a flare.
    private static let materials: Data = {
        var lump = ByteBuilder()
        for (name, surface, contents) in [("test/wall", 0x10, 1), ("test/fog", 0x80, 0x40), ("test/flare", 0, 0)] {
            lump.append(text: name, paddedTo: 64)
            lump.append(UInt32(surface))
            lump.append(UInt32(contents))
        }
        return lump.data
    }()

    /// The six planes of a box 128 units wide, then the one that splits the room.
    private static let planes: Data = {
        var lump = ByteBuilder()
        for (normal, distance) in [
            ([-1, 0, 0], 64), ([1, 0, 0], 64), ([0, -1, 0], 64), ([0, 1, 0], 64), ([0, 0, -1], 0), ([0, 0, 1], 128),
            ([1, 0, 0], 0),
        ] as [([Float], Float)] {
            for number in normal + [distance] { lump.append(number) }
        }
        return lump.data
    }()

    /// One node with a leaf on each side.
    private static let nodes = numbers([6, -1, -2, -64, -64, 0, 64, 64, 128])

    /// Two leafs, each in a cluster of its own.
    private static let leafs = numbers([
        0, 0, 0, -64, 0, 64, 64, 128, 0, 2, 0, 1,
        1, 0, -64, -64, 0, 0, 64, 128, 2, 2, 0, 0,
    ])

    /// The world, with every surface and brush.
    private static let models: Data = {
        var lump = ByteBuilder()
        for number in [-64, -64, 0, 64, 64, 128] as [Float] { lump.append(number) }
        for number in [0, 4, 0, 1] as [Int32] { lump.append(number) }
        return lump.data
    }()

    /// The brush's six sides.
    private static let brushSides = numbers((0..<6).flatMap { [$0, 1] })

    /// Four corners of a square, then nine points of a patch.
    private static let vertices: Data = {
        var lump = ByteBuilder()
        for index in 0..<13 {
            let column = Float(index < 4 ? index % 2 : (index - 4) % 3)
            let row = Float(index < 4 ? index / 2 : (index - 4) / 3)
            for number in [column * 32, row * 32, 0, column, row, column / 2, row / 2, 0, 0, 1] { lump.append(number) }
            lump.append(bytes: [UInt8(index), 100, 200, 255])
        }
        return lump.data
    }()

    /// A fog in the brush, seen through its top.
    private static let fogs: Data = {
        var lump = ByteBuilder()
        lump.append(text: "test/fog", paddedTo: 64)
        lump.append(Int32(0))
        lump.append(Int32(5))
        return lump.data
    }()

    /// A planar surface, a patch, a triangle soup and a flare.
    private static let surfaces: Data = {
        var lump = ByteBuilder()
        for fields in [
            [0, -1, 1, 0, 4, 0, 6, 0], [0, 0, 2, 4, 9, 0, 0, 1], [0, -1, 3, 0, 3, 6, 3, -3],
            [2, -1, 4, 0, 0, 0, 0, -1],
        ] as [[Int32]] {
            for number in fields { lump.append(number) }
            for number in [8, 16, 32, 64] as [Int32] { lump.append(number) }
            for number in [1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1] as [Float] { lump.append(number) }
            let side: Int32 = fields[2] == 2 ? 3 : 0
            lump.append(side)
            lump.append(side)
        }
        return lump.data
    }()

    /// Two lightmaps, each of one colour.
    private static let lightmaps =
        Data(repeating: 50, count: 128 * 128 * 3) + Data(repeating: 60, count: 128 * 128 * 3)

    /// The light at each of the 3 by 3 by 2 points of the grid.
    private static let lightGrid = Data((0..<(3 * 3 * 2 * 8)).map { UInt8($0) })

    /// Two clusters: the first sees only itself, and the second sees both.
    private static let visibility = numbers([2, 1]) + Data([0b01, 0b11])
}
