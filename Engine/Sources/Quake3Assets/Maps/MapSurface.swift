// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The shape of a map's surface, which says how its vertices are used (`mapSurfaceType_t`, `qfiles.h`).
///
/// ``MapSurface`` has one. Only patches have a size of their own.
///
/// ```swift
/// if case .patch(let width, let height) = surface.kind { subdivide(width, height) }
/// ```
public enum MapSurfaceKind: Equatable, Sendable {
    /// A flat face made of triangles.
    case planar

    /// A curved surface, as a grid of `width` × `height` control points in rows, both odd and from 3 to 31.
    case patch(width: Int, height: Int)

    /// Triangles in any position, from a model built into the map.
    case triangleSoup

    /// A point that glows, without vertices that are drawn.
    case flare
}

/// How something that uses a material is lit (`LIGHTMAP_*`, `tr_local.h`).
///
/// The same material name gives a different look for each kind of lighting. A map's surfaces have one in the
/// file, where the special cases are negative numbers.
///
/// ```swift
/// if case .lightmap(let index) = surface.lighting { bind(map.lightmaps[index]) }
/// ```
public enum MaterialLighting: Equatable, Hashable, Sendable {
    /// By the map's lightmap at this index.
    case lightmap(Int)

    /// Not by a lightmap: things that move are lit by the light around them (`LIGHTMAP_NONE`).
    case dynamic

    /// Fully bright, as if by a white lightmap (`LIGHTMAP_WHITEIMAGE`).
    case white

    /// By the colours of its vertices (`LIGHTMAP_BY_VERTEX`).
    case vertex

    /// Not at all, for menus and the status bar (`LIGHTMAP_2D`).
    case flat
}

/// A vertex of a map's surface, or a control point of a curved one (`drawVert_t`, `qfiles.h`).
///
/// ``MapSurface/vertices`` lists a surface's.
///
/// ```swift
/// let box = Bounds(containing: map.vertices[surface.vertices].map(\.position))
/// ```
public struct MapVertex: Equatable, Sendable {
    /// The position in world units.
    public let position: Vector3

    /// The position in the material's images, where 1 is a whole image.
    public let textureCoordinates: SIMD2<Float>

    /// The position in the surface's lightmap, from 0 to 1.
    public let lightmapCoordinates: SIMD2<Float>

    /// The direction the surface faces here, of unit length.
    public let normal: Vector3

    /// The light on the vertex as red, green, blue and alpha, before it is brightened for display.
    public let colour: SIMD4<UInt8>

    /// Reads a vertex from its lump.
    ///
    /// - Parameter reader: The reader at the record, which is consumed.
    /// - Throws: `MalformedDataError` when the record is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        position = try reader.readVector()
        textureCoordinates = try reader.readPair()
        lightmapCoordinates = try reader.readPair()
        normal = try reader.readVector()
        colour = SIMD4(
            try reader.read(UInt8.self), try reader.read(UInt8.self), try reader.read(UInt8.self),
            try reader.read(UInt8.self))
    }
}

/// Something the map draws (`dsurface_t`, `qfiles.h`).
///
/// The place of its block in the lightmap is in the file for the map compiler's use only, so it isn't kept.
///
/// ```swift
/// let corners = map.indexes[surface.indexes].map { surface.vertices.lowerBound + $0 }
/// ```
public struct MapSurface: Equatable, Sendable {
    /// The largest number of control points along a side of a patch (`MAX_PATCH_SIZE`, `cm_patch.h`, less the
    /// one that must be odd).
    static let maximumPatchSide = 31

    /// The index in ``BSPFile/materials`` of the surface's material.
    public let materialIndex: Int

    /// The index in ``BSPFile/fogs`` of the fog the surface is in, or `nil` for none.
    public let fogIndex: Int?

    /// The fog number as the file stores it, -1 for none.
    ///
    /// The renderer adds 1 to it without checking it, as `R_LoadSurfaces` does (`tr_bsp.c`), so a surface of a
    /// map without fogs can still name fog 1; ``fogIndex`` is `nil` there.
    public let fogNumber: Int

    /// The surface's shape.
    public let kind: MapSurfaceKind

    /// The surface's vertices in ``BSPFile/vertices``.
    ///
    /// For a patch, exactly its control points.
    public let vertices: Range<Int>

    /// The surface's corners in ``BSPFile/indexes``, three to a triangle, each counted from its first vertex.
    ///
    /// Patches have none that mean anything.
    public let indexes: Range<Int>

    /// How the surface is lit.
    public let lighting: MaterialLighting

    /// The centre of a flare, in world units.
    ///
    /// Nothing uses it for other surfaces.
    public let lightmapOrigin: Vector3

    /// Three vectors whose meaning depends on ``kind``.
    ///
    /// A flat face has its normal in the third. A patch has, in the first two, the corners of the box round
    /// all the patches that must be subdivided alike so that no cracks show. A flare has its colour in the
    /// first and its direction in the third.
    public let lightmapVectors: [Vector3]

    /// Reads a surface from its lump.
    ///
    /// ``BSPFile`` checks the values of the indexes afterwards, because that needs their lump.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when an index, the shape or a patch's size is bad.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        materialIndex = try directory.index(into: .materials, from: &reader)
        var fogReader = reader
        fogNumber = Int((try? fogReader.read(Int32.self)) ?? -1)
        fogIndex = try Self.fogIndex(from: &reader, in: directory)
        let kindStart = reader
        let shape = try reader.read(Int32.self)
        let verticesStart = reader
        let storedVertices = try directory.range(in: .vertices, from: &reader)
        indexes = try directory.range(in: .indexes, from: &reader)
        lighting = try Self.lighting(from: &reader, lightmapCount: directory.count(of: .lightmaps))
        try reader.skip(16)
        lightmapOrigin = try reader.readVector()
        lightmapVectors = [try reader.readVector(), try reader.readVector(), try reader.readVector()]
        let sizeStart = reader
        let width = Int(try reader.read(Int32.self))
        let height = Int(try reader.read(Int32.self))
        switch shape {
        case 1: kind = .planar
        case 2:
            let sides = 3...Self.maximumPatchSide
            guard sides.contains(width), sides.contains(height), width % 2 == 1, height % 2 == 1 else {
                throw sizeStart.malformed("a patch of \(width) by \(height) points")
            }
            guard storedVertices.lowerBound + width * height <= directory.count(of: .vertices) else {
                throw verticesStart.malformed("a patch of \(width) by \(height) points runs past the vertices")
            }
            kind = .patch(width: width, height: height)
        case 3: kind = .triangleSoup
        case 4: kind = .flare
        default: throw kindStart.malformed("surface type \(shape)")
        }
        if case .patch = kind {
            // id takes the number of points from the patch's size, never from the number of vertices.
            vertices = storedVertices.lowerBound..<(storedVertices.lowerBound + width * height)
        } else {
            vertices = storedVertices
        }
    }

    /// Reads the number of a surface's fog.
    ///
    /// Many of id's maps have fog number 0 in a map without fog. It is taken as none, where id's renderer
    /// looks past the end of its list.
    ///
    /// - Parameters:
    ///   - reader: The reader at the number, which is consumed.
    ///   - directory: The file's directory.
    /// - Returns: The fog's index, or `nil` for none.
    /// - Throws: `MalformedDataError` when the map has fogs but not this one.
    private static func fogIndex(
        from reader: inout BinaryReader, in directory: BSPDirectory
    ) throws(MalformedDataError) -> Int? {
        let start = reader
        let number = Int(try reader.read(Int32.self))
        let count = directory.count(of: .fogs)
        if number == -1 || count == 0 { return nil }
        guard (0..<count).contains(number) else { throw start.malformed("\(number) is not one of the \(count) fogs") }
        return number
    }

    /// Reads the number of a surface's lightmap.
    ///
    /// - Parameters:
    ///   - reader: The reader at the number, which is consumed.
    ///   - lightmapCount: The number of lightmaps in the file. A lightmap it doesn't have means lighting by
    ///     vertex, as in `R_FindShader` (`tr_shader.c`).
    /// - Returns: The lighting.
    /// - Throws: `MalformedDataError` when the number is below those id defines.
    private static func lighting(
        from reader: inout BinaryReader, lightmapCount: Int
    ) throws(MalformedDataError) -> MaterialLighting {
        let start = reader
        let number = Int(try reader.read(Int32.self))
        switch number {
        case 0...: return number < lightmapCount ? .lightmap(number) : .vertex
        case -1: return .dynamic
        case -2: return .white
        case -3: return .vertex
        case -4: return .flat
        default: throw start.malformed("lightmap \(number)")
        }
    }
}
