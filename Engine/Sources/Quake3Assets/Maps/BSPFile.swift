// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A compiled map, version 46 (`dheader_t` and the rest, `qfiles.h`).
///
/// It holds what the file holds, with every index checked, so that collision and the renderer can follow them
/// without checks of their own. Decoding fails where id's engine would read outside the file or never finish,
/// and accepts whatever it can play. ``GameAssets`` reads maps by name.
///
/// ```swift
/// let map = try BSPFile(contents: bytes, file: "maps/q3dm1.bsp")
/// for surface in map.surfaces[map.models[0].surfaces] { draw(surface) }
/// ```
public struct BSPFile: Equatable, Sendable {
    /// The number of areas a map can have (`MAX_MAP_AREAS`).
    static let maximumAreaCount = 256

    /// The number of models a map can have, the world included (`MAX_SUBMODELS`, `cm_local.h`).
    static let maximumModelCount = 256

    /// The checksum of the whole file, by which a server and its clients check that they have the same map
    /// (`CM_LoadMap`, `cm_load.c`).
    public let checksum: UInt32

    /// What the map's author placed in it, the world first.
    public let entities: [MapEntity]

    /// The entity lump as it is in the file, which the game module reads a word at a time (`CM_EntityString`,
    /// `cm_load.c`).
    ///
    /// ``entities`` has the same text read. The game ends it at its first zero byte, as id's does.
    public let entityText: [UInt8]

    /// The materials that ``brushes``, ``brushSides`` and ``surfaces`` refer to.
    public let materials: [MapMaterial]

    /// The planes that ``nodes`` and ``brushSides`` refer to.
    public let planes: [Plane]

    /// The tree that divides the world, from its root at index 0.
    public let nodes: [MapNode]

    /// The regions at the ends of the tree.
    public let leafs: [MapLeaf]

    /// The surfaces each leaf touches, as indexes into ``surfaces``. ``MapLeaf/surfaces`` has a leaf's part.
    public let leafSurfaces: [Int]

    /// The brushes each leaf touches, as indexes into ``brushes``. ``MapLeaf/brushes`` has a leaf's part.
    public let leafBrushes: [Int]

    /// The world at index 0, then the parts of the map that move.
    public let models: [MapModel]

    /// The solids that things collide with.
    public let brushes: [MapBrush]

    /// The sides of ``brushes``.
    public let brushSides: [MapBrushSide]

    /// The vertices and control points of ``surfaces``.
    public let vertices: [MapVertex]

    /// The corners of the surfaces' triangles, each counted from its surface's first vertex.
    public let indexes: [Int32]

    /// The brushes filled with fog.
    public let fogs: [MapFog]

    /// What is drawn.
    public let surfaces: [MapSurface]

    /// The light on the surfaces.
    public let lightmaps: [Lightmap]

    /// The light in the air, or `nil` when the file's doesn't fit the world, which id only warns of.
    public let lightGrid: LightGrid?

    /// Which parts of the world can see each other.
    public let visibility: MapVisibility

    /// Decodes a map, one lump after the other.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` with the lump and the place when the file is not a usable map.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        let directory = try BSPDirectory(contents: contents, file: file)
        try self.init(
            tree: try TreePart(of: directory), solids: try SolidPart(of: directory),
            drawing: try DrawingPart(of: directory), light: try LightPart(of: directory),
            checksum: BlockChecksum.checksum(of: contents), directory: directory)
    }

    /// Puts together the parts of a map and checks what needs more than one of them.
    ///
    /// - Parameters:
    ///   - tree: The world's tree and what its leafs list.
    ///   - solids: What things collide with.
    ///   - drawing: What is drawn.
    ///   - light: The entities and the light.
    ///   - checksum: The checksum of the whole file.
    ///   - directory: The file's directory, for error messages.
    /// - Throws: `MalformedDataError` when a triangle, a fog or the tree is bad.
    private init(
        tree: TreePart, solids: SolidPart, drawing: DrawingPart, light: LightPart, checksum: UInt32,
        directory: BSPDirectory
    ) throws(MalformedDataError) {
        self.checksum = checksum
        entities = light.entities
        entityText = light.entityText
        materials = solids.materials
        planes = solids.planes
        nodes = tree.nodes
        leafs = tree.leafs
        leafSurfaces = tree.leafSurfaces
        leafBrushes = tree.leafBrushes
        models = solids.models
        brushes = solids.brushes
        brushSides = solids.brushSides
        vertices = drawing.vertices
        indexes = drawing.indexes
        fogs = solids.fogs
        surfaces = drawing.surfaces
        lightmaps = light.lightmaps
        visibility = light.visibility
        lightGrid = solids.models.first.flatMap { world in
            LightGrid(
                samples: light.gridSamples, world: world.bounds, cellSize: LightGrid.cellSize(for: light.entities.first)
            )
        }
        try checkTree(in: directory)
        try checkTriangles(in: directory)
        try checkFogs(in: directory)
    }

    /// Decodes a map with its parts at the same time.
    ///
    /// The result, and the error when there is one, are those of ``init(contents:file:)``.
    ///
    /// ```swift
    /// let map = try await BSPFile.decodingInParallel(contents: bytes, file: "maps/q3dm1.bsp")
    /// ```
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Returns: The map.
    /// - Throws: `MalformedDataError` with the lump and the place when the file is not a usable map.
    public static func decodingInParallel(
        contents: [UInt8], file: String
    ) async throws(MalformedDataError) -> BSPFile {
        let directory = try BSPDirectory(contents: contents, file: file)
        // Results, not errors, cross the tasks: the first bad part in the order above must win, whichever task
        // ends first.
        async let tree = Result { () throws(MalformedDataError) in try TreePart(of: directory) }
        async let solids = Result { () throws(MalformedDataError) in try SolidPart(of: directory) }
        async let drawing = Result { () throws(MalformedDataError) in try DrawingPart(of: directory) }
        async let light = Result { () throws(MalformedDataError) in try LightPart(of: directory) }
        async let checksum = BlockChecksum.checksum(of: contents)
        let parts = await (tree, solids, drawing, light)
        return try BSPFile(
            tree: try parts.0.get(), solids: try parts.1.get(), drawing: try parts.2.get(),
            light: try parts.3.get(), checksum: await checksum, directory: directory)
    }
}

extension BSPFile {
    /// Checks that following the nodes' children from the root always ends at a leaf.
    ///
    /// A node reached twice would make id's engine go round for ever, or at least too often.
    ///
    /// - Parameter directory: The file's directory, for error messages.
    /// - Throws: `MalformedDataError` at the first node reached twice.
    private func checkTree(in directory: BSPDirectory) throws(MalformedDataError) {
        var isReached = [Bool](repeating: false, count: nodes.count)
        var waiting = [0]
        while let index = waiting.popLast() {
            if isReached[index] {
                let reader = directory.reader(of: .nodes)
                throw reader.malformed(
                    "node \(index) is in the tree twice", at: index * BSPLump.nodes.recordSize)
            }
            isReached[index] = true
            for case .node(let child) in [nodes[index].front, nodes[index].back] { waiting.append(child) }
        }
    }

    /// Checks that the triangles of every surface use only that surface's vertices.
    ///
    /// - Parameter directory: The file's directory, for error messages.
    /// - Throws: `MalformedDataError` at the first corner that is not a vertex of its surface.
    private func checkTriangles(in directory: BSPDirectory) throws(MalformedDataError) {
        for surface in surfaces where surface.kind == .planar || surface.kind == .triangleSoup {
            let limit = Int32(surface.vertices.count)
            for corner in surface.indexes where indexes[corner] < 0 || indexes[corner] >= limit {
                let reader = directory.reader(of: .indexes)
                throw reader.malformed(
                    "\(indexes[corner]) is not one of its surface's \(limit) vertices",
                    at: corner * BSPLump.indexes.recordSize)
            }
        }
    }

    /// Checks that the visible side of every fog is a side of its brush.
    ///
    /// - Parameter directory: The file's directory, for error messages.
    /// - Throws: `MalformedDataError` at the first fog whose brush has no such side.
    private func checkFogs(in directory: BSPDirectory) throws(MalformedDataError) {
        for (index, fog) in fogs.enumerated() {
            let sideCount = brushes[fog.brushIndex].sides.count
            guard let side = fog.visibleSide, side >= sideCount else { continue }
            let reader = directory.reader(of: .fogs)
            throw reader.malformed(
                "fog side \(side) of a brush with \(sideCount)", at: index * BSPLump.fogs.recordSize)
        }
    }
}
