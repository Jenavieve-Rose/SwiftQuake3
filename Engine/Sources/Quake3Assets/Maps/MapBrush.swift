// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A convex solid that things collide with (`dbrush_t`, `qfiles.h`).
///
/// It is the space behind all of its sides' planes. The first six sides are axial, in the order −x, +x, −y,
/// +y, −z, +z, so their planes give the brush's box.
///
/// ```swift
/// let contents = map.materials[brush.materialIndex].contents
/// for side in map.brushSides[brush.sides] { clip(against: map.planes[side.planeIndex]) }
/// ```
public struct MapBrush: Equatable, Sendable {
    /// The number of axial sides that every brush starts with.
    public static let axialSideCount = 6

    /// The brush's sides in ``BSPFile/brushSides``, at least ``axialSideCount``.
    public let sides: Range<Int>

    /// The index in ``BSPFile/materials`` of the material that says what fills the brush.
    public let materialIndex: Int

    /// Reads a brush from its lump.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when an index is bad or the brush has too few sides.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        let start = reader
        sides = try directory.range(in: .brushSides, from: &reader)
        guard sides.count >= Self.axialSideCount else {
            throw start.malformed("a brush has \(sides.count) sides, fewer than \(Self.axialSideCount)")
        }
        materialIndex = try directory.index(into: .materials, from: &reader)
    }
}

/// A side of a brush (`dbrushside_t`, `qfiles.h`).
///
/// ``MapBrush/sides`` lists a brush's. Hitting one gives its material's surface flags.
///
/// ```swift
/// let plane = map.planes[side.planeIndex]
/// ```
public struct MapBrushSide: Equatable, Sendable {
    /// The index in ``BSPFile/planes`` of the side's plane, whose normal points out of the brush.
    public let planeIndex: Int

    /// The index in ``BSPFile/materials`` of the side's material.
    public let materialIndex: Int

    /// Reads a side from its lump.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when an index is bad.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        planeIndex = try directory.index(into: .planes, from: &reader)
        materialIndex = try directory.index(into: .materials, from: &reader)
    }
}

/// A brush filled with fog (`dfog_t`, `qfiles.h`).
///
/// The fog's colour and density are ``MaterialDefinition/fog`` of its material.
///
/// ```swift
/// if let index = surface.fogIndex { blend(with: map.fogs[index]) }
/// ```
public struct MapFog: Equatable, Sendable {
    /// The name of the fog's material.
    public let materialName: String

    /// The index in ``BSPFile/brushes`` of the brush the fog fills.
    public let brushIndex: Int

    /// The position among the brush's sides of the one the fog can be seen through, or `nil` when the fog
    /// starts at once everywhere.
    public let visibleSide: Int?

    /// Reads a fog from its lump.
    ///
    /// ``BSPFile`` checks the side afterwards, because that needs the brush.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when the brush or the side is bad.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        materialName = try reader.readText(width: GamePath.maximumLength)
        brushIndex = try directory.index(into: .brushes, from: &reader)
        let start = reader
        let side = Int(try reader.read(Int32.self))
        guard side >= -1 else { throw start.malformed("fog side \(side)") }
        visibleSide = side == -1 ? nil : side
    }
}
