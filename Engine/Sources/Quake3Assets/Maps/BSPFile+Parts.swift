// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The world's tree and what its leafs list, decoded by one task.
///
/// The four parts divide a map's lumps so that ``BSPFile/decodingInParallel(contents:file:)`` can decode them at
/// the same time. Each needs only the directory, and ``BSPFile`` checks what concerns two of them.
struct TreePart: Sendable {
    /// The inner nodes, at least one.
    let nodes: [MapNode]

    /// The leafs, at least one.
    let leafs: [MapLeaf]

    /// The surfaces each leaf touches.
    let leafSurfaces: [Int]

    /// The brushes each leaf touches.
    let leafBrushes: [Int]

    /// Decodes the part.
    ///
    /// - Parameter directory: The file's directory.
    /// - Throws: `MalformedDataError` at the first bad record, or when a lump that can't be empty is.
    init(of directory: BSPDirectory) throws(MalformedDataError) {
        try directory.requireRecords(in: .nodes)
        try directory.requireRecords(in: .leafs)
        nodes = try directory.records(of: .nodes) { reader throws(MalformedDataError) in
            try MapNode(reading: &reader, in: directory)
        }
        leafs = try directory.records(of: .leafs) { reader throws(MalformedDataError) in
            try MapLeaf(reading: &reader, in: directory)
        }
        leafSurfaces = try directory.records(of: .leafSurfaces) { reader throws(MalformedDataError) in
            try directory.index(into: .surfaces, from: &reader)
        }
        leafBrushes = try directory.records(of: .leafBrushes) { reader throws(MalformedDataError) in
            try directory.index(into: .brushes, from: &reader)
        }
    }
}

/// What things collide with, and the lists it refers to, decoded by one task.
///
/// See ``TreePart`` for how the parts divide the work.
struct SolidPart: Sendable {
    /// The materials, at least one.
    let materials: [MapMaterial]

    /// The planes, at least one.
    let planes: [Plane]

    /// The world and the parts that move, from 1 to ``BSPFile/maximumModelCount``.
    let models: [MapModel]

    /// The brushes.
    let brushes: [MapBrush]

    /// The brushes' sides.
    let brushSides: [MapBrushSide]

    /// The brushes filled with fog.
    let fogs: [MapFog]

    /// Decodes the part.
    ///
    /// - Parameter directory: The file's directory.
    /// - Throws: `MalformedDataError` at the first bad record, or when there are too few or too many.
    init(of directory: BSPDirectory) throws(MalformedDataError) {
        try directory.requireRecords(in: .materials)
        try directory.requireRecords(in: .planes)
        try directory.requireRecords(in: .models)
        let modelCount = directory.count(of: .models)
        guard modelCount <= BSPFile.maximumModelCount else {
            throw directory.reader(of: .models).malformed(
                "\(modelCount) models, more than \(BSPFile.maximumModelCount)")
        }
        materials = try directory.records(of: .materials) { reader throws(MalformedDataError) in
            try MapMaterial(reading: &reader)
        }
        planes = try directory.records(of: .planes) { reader throws(MalformedDataError) in
            Plane(normal: try reader.readVector(), distance: try reader.readFloat())
        }
        models = try directory.records(of: .models) { reader throws(MalformedDataError) in
            try MapModel(reading: &reader, in: directory)
        }
        brushes = try directory.records(of: .brushes) { reader throws(MalformedDataError) in
            try MapBrush(reading: &reader, in: directory)
        }
        brushSides = try directory.records(of: .brushSides) { reader throws(MalformedDataError) in
            try MapBrushSide(reading: &reader, in: directory)
        }
        fogs = try directory.records(of: .fogs) { reader throws(MalformedDataError) in
            try MapFog(reading: &reader, in: directory)
        }
    }
}

/// What is drawn, decoded by one task.
///
/// See ``TreePart`` for how the parts divide the work.
struct DrawingPart: Sendable {
    /// The vertices and control points.
    let vertices: [MapVertex]

    /// The triangles' corners.
    let indexes: [Int32]

    /// The surfaces.
    let surfaces: [MapSurface]

    /// Decodes the part.
    ///
    /// - Parameter directory: The file's directory.
    /// - Throws: `MalformedDataError` at the first bad record.
    init(of directory: BSPDirectory) throws(MalformedDataError) {
        vertices = try directory.records(of: .vertices) { reader throws(MalformedDataError) in
            try MapVertex(reading: &reader)
        }
        indexes = try directory.records(of: .indexes) { reader throws(MalformedDataError) in
            try reader.read(Int32.self)
        }
        surfaces = try directory.records(of: .surfaces) { reader throws(MalformedDataError) in
            try MapSurface(reading: &reader, in: directory)
        }
    }
}

/// The entities and the light, decoded by one task.
///
/// See ``TreePart`` for how the parts divide the work.
struct LightPart: Sendable {
    /// What the map's author placed in it.
    let entities: [MapEntity]

    /// The entity lump as it is in the file.
    let entityText: [UInt8]

    /// The light on the surfaces.
    let lightmaps: [Lightmap]

    /// The whole light grid lump. ``LightGrid`` needs the world's box as well.
    let gridSamples: [UInt8]

    /// Which parts of the world can see each other.
    let visibility: MapVisibility

    /// Decodes the part.
    ///
    /// - Parameter directory: The file's directory.
    /// - Throws: `MalformedDataError` when the entities' text or the visibility is bad.
    init(of directory: BSPDirectory) throws(MalformedDataError) {
        entities = try MapEntity.list(reading: directory.reader(of: .entities))
        var text = directory.reader(of: .entities)
        entityText = try text.readBytes(text.remaining)
        lightmaps = try directory.records(of: .lightmaps) { reader throws(MalformedDataError) in
            try Lightmap(reading: &reader)
        }
        var grid = directory.reader(of: .lightGrid)
        gridSamples = try grid.readBytes(grid.remaining)
        var rows = directory.reader(of: .visibility)
        visibility = try MapVisibility(reading: &rows)
    }
}

extension BSPDirectory {
    /// Checks that a lump the engine can't do without has something in it.
    ///
    /// - Parameter lump: The lump.
    /// - Throws: `MalformedDataError` when it has no record.
    fileprivate func requireRecords(in lump: BSPLump) throws(MalformedDataError) {
        guard count(of: lump) > 0 else { throw reader(of: lump).malformed("the map has no \(lump.name)") }
    }
}
