// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A part of a model with one material (`md3Surface_t`, `qfiles.h`).
///
/// A skin can give the part another material by its ``name``. All frames share the triangles and the positions in
/// the material's images; only ``vertices`` differ.
///
/// ```swift
/// for vertex in surface.vertices(inFrame: 0) { box.insert(vertex.position) }
/// ```
public struct ModelSurface: Equatable, Sendable {
    /// The name that skins use, in lower case and without a trailing `_1` or `_2`.
    ///
    /// id's data has such endings in the less detailed versions of some models.
    public let name: String

    /// The names of the materials, of which the renderer uses the first unless a skin or the entity's number
    /// picks another.
    public let materialNames: [String]

    /// The corners of the triangles, three to each, as positions among a frame's vertices.
    public let indexes: [Int32]

    /// The position of each vertex in the material's images, where 1 is a whole image.
    public let textureCoordinates: [SIMD2<Float>]

    /// The vertices of all frames: every vertex of frame 0, then every vertex of frame 1, and so on.
    public let vertices: [ModelVertex]

    /// The number of vertices in each frame.
    public var vertexCount: Int { textureCoordinates.count }

    /// Returns the vertices of one frame.
    ///
    /// ```swift
    /// let corners = surface.vertices(inFrame: entity.frame)
    /// ```
    ///
    /// - Parameter frame: The frame, which the model must have.
    /// - Returns: The vertices, in the order ``indexes`` counts them.
    public func vertices(inFrame frame: Int) -> ArraySlice<ModelVertex> {
        vertices[(frame * vertexCount)..<((frame + 1) * vertexCount)]
    }

    /// Reads a surface and finds where the next one starts.
    ///
    /// - Parameters:
    ///   - file: A reader at the start of the file.
    ///   - start: The distance in bytes from the start of the file to the surface.
    ///   - name: The surface's name in error messages.
    ///   - frameCount: The number of frames of the model.
    /// - Returns: The surface, and its size in bytes.
    /// - Throws: `MalformedDataError` when the surface has too much in it or refers to something outside the file.
    static func reading(
        _ file: BinaryReader, at start: Int, name: String, frameCount: Int
    ) throws(MalformedDataError) -> (surface: ModelSurface, size: Int) {
        let whole = try file.section(name, at: start, count: max(file.remaining - start, 0))
        let header = try ModelSurfaceHeader(reading: whole, name: name, frameCount: frameCount)
        let vertexCount = header.vertexCount
        var triangles = try whole.section(
            "\(name) triangles", at: header.trianglesStart, count: header.triangleCount * 3 * MemoryLayout<Int32>.size)
        let indexes = try triangles.readArray(header.triangleCount * 3) { reader throws(MalformedDataError) in
            let start = reader
            let index = try reader.read(Int32.self)
            guard index >= 0, index < vertexCount else {
                throw start.malformed("\(index) is not one of the \(vertexCount) vertices")
            }
            return index
        }
        // Each is a name and a number that the renderer fills in.
        var materials = try whole.section(
            "\(name) materials", at: header.materialsStart, count: header.materialCount * 68)
        let materialNames = try materials.readArray(header.materialCount) { reader throws(MalformedDataError) in
            let name = try reader.readText(width: GamePath.maximumLength)
            try reader.skip(4)
            return name
        }
        var coordinates = try whole.section("\(name) coordinates", at: header.coordinatesStart, count: vertexCount * 8)
        let textureCoordinates = try coordinates.readArray(vertexCount) { reader throws(MalformedDataError) in
            try reader.readPair()
        }
        let total = frameCount * vertexCount
        var positions = try whole.section("\(name) vertices", at: header.verticesStart, count: total * ModelVertex.size)
        let vertices = try positions.readArray(total) { reader throws(MalformedDataError) in
            try ModelVertex(reading: &reader)
        }
        let surface = ModelSurface(
            name: nameForSkins(header.name), materialNames: materialNames, indexes: indexes,
            textureCoordinates: textureCoordinates, vertices: vertices)
        return (surface, header.size)
    }

    /// Returns a surface's name as skins write it.
    ///
    /// - Parameter name: The name in the file.
    /// - Returns: The name in lower case, without its last two characters if the first of those is `_`.
    private static func nameForSkins(_ name: String) -> String {
        let bytes = name.lowercasedASCII.gameBytes
        guard bytes.count > 2, bytes[bytes.count - 2] == UInt8(ascii: "_") else { return String(gameBytes: bytes) }
        return String(gameBytes: bytes.dropLast(2))
    }
}

/// The fixed part at the start of a surface, with its counts checked (`md3Surface_t`, `qfiles.h`).
///
/// ``ModelSurface`` reads it first, to know where the arrays are. Each position counts from the surface's start.
private struct ModelSurfaceHeader {
    /// The size in a file, in bytes.
    private static let byteCount = 108

    /// The surface's name as the file has it.
    let name: String

    /// The number of materials.
    let materialCount: Int

    /// The number of vertices in each frame.
    let vertexCount: Int

    /// The number of triangles.
    let triangleCount: Int

    /// The position of the triangles.
    let trianglesStart: Int

    /// The position of the materials.
    let materialsStart: Int

    /// The position of the texture coordinates.
    let coordinatesStart: Int

    /// The position of the vertices.
    let verticesStart: Int

    /// The surface's whole size in bytes, which leads to the next one.
    let size: Int

    /// Reads a header.
    ///
    /// - Parameters:
    ///   - surface: A reader at the start of the surface.
    ///   - label: The surface's name in error messages.
    ///   - frameCount: The number of frames of the model.
    /// - Throws: `MalformedDataError` when a count or the size is impossible.
    init(reading surface: BinaryReader, name label: String, frameCount: Int) throws(MalformedDataError) {
        var header = try surface.section(label, at: 0, count: Self.byteCount)
        try header.skip(4)
        name = try header.readText(width: GamePath.maximumLength)
        try header.skip(4)
        let beforeCounts = header
        let surfaceFrameCount = Int(try header.read(Int32.self))
        materialCount = Int(try header.read(Int32.self))
        vertexCount = Int(try header.read(Int32.self))
        triangleCount = Int(try header.read(Int32.self))
        guard surfaceFrameCount == frameCount else {
            throw beforeCounts.malformed("\(surfaceFrameCount) frames in a model of \(frameCount)")
        }
        guard (0...MD3Model.maximumVertexCount).contains(vertexCount),
            (0...MD3Model.maximumTriangleCount).contains(triangleCount), materialCount >= 0
        else {
            throw beforeCounts.malformed(
                "\(vertexCount) vertices, \(triangleCount) triangles and \(materialCount) materials")
        }
        trianglesStart = Int(try header.read(Int32.self))
        materialsStart = Int(try header.read(Int32.self))
        coordinatesStart = Int(try header.read(Int32.self))
        verticesStart = Int(try header.read(Int32.self))
        let beforeEnd = header
        size = Int(try header.read(Int32.self))
        guard size >= Self.byteCount else { throw beforeEnd.malformed("a surface of \(size) bytes") }
    }
}
