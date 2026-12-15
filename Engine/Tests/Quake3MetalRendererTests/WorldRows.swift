// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The rows `Reference/id/assets_world.c` writes for a loaded world and a tessellated patch, made from the port's
/// values.
///
/// Each function mirrors one of the capture's writers, so a replay compares the port's world with id's field by
/// field, floats as their bits.
///
/// ```swift
/// let rows = WorldRows.rows(of: world, materials: registry, models: models)
/// ```
enum WorldRows {
    /// The patch kind's number in id's `surfaceType_t`, by which a surface row names its kind.
    static func kind(of shape: WorldSurfaceShape) -> Int {
        switch shape {
        case .skipped: 1
        case .face: 2
        case .grid: 3
        case .triangles: 4
        case .flare: 8
        }
    }

    /// Returns the rows of a loaded world: lightmaps, counts, fogs, surfaces, nodes, marks, brush models, grid
    /// and remappings, as `WriteWorld` orders them.
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - shaderCount: The number of shaders in the map file.
    ///   - lightmapCount: The lightmaps in the map file, which id counts even when vertex lighting makes none.
    ///   - materials: The registry the world was loaded with.
    ///   - writesLightmaps: Whether lightmaps are written: not with vertex lighting.
    /// - Returns: The rows.
    static func rows(
        of world: RenderWorld, shaderCount: Int, lightmapCount: Int, materials: MaterialRegistry, writesLightmaps: Bool
    ) -> [[String]] {
        var rows: [[String]] = []
        if writesLightmaps {
            for (index, image) in world.lightmapImages.enumerated() {
                let checksum = BlockChecksum.checksum(of: image.pixels).eightHexadecimalDigits
                rows.append(["lightmap", "\(index) *lightmap\(index) \(checksum)"])
            }
        }
        rows.append([
            "world",
            [
                shaderCount, lightmapCount, world.fogs.count, world.surfaces.count, world.markSurfaces.count,
                world.nodes.count, world.decisionNodeCount, world.clusterCount, world.clusterBytes,
            ].map(String.init).joined(separator: " "),
        ])
        for (index, fog) in world.fogs.enumerated().dropFirst() { rows.append(fogRow(index, fog)) }
        for (index, surface) in world.surfaces.enumerated() { rows += surfaceRows(index, surface, materials) }
        for (index, node) in world.nodes.enumerated() { rows.append(nodeRow(index, node, world)) }
        rows += world.markSurfaces.map { ["mark", "\($0)"] }
        for (index, model) in world.submodels.enumerated() {
            rows.append([
                "submodel", "*\(index) \(spaced(model.bounds)) \(model.surfaces.lowerBound) \(model.surfaces.count)",
            ])
        }
        if let grid = world.lightGrid {
            let size = "\(grid.size.x) \(grid.size.y) \(grid.size.z)"
            rows.append([
                "lightgrid", "\(spaced(grid.origin)) \(spaced(grid.cellSize)) \(spaced(grid.inverseCellSize)) \(size)",
            ])
            let points = grid.size.x * grid.size.y * grid.size.z
            let checksum = BlockChecksum.checksum(of: Array(grid.samples.prefix(points * 8))).eightHexadecimalDigits
            rows.append(["gridpoints", "\(points) \(checksum)"])
        }
        for number in 0..<materials.count {
            let material = materials[MaterialHandle(rawValue: number)]
            guard let remapped = material.remapped else { continue }
            rows.append(["remapped", "\(material.name) \(material.lightmap.rawIndex) \(materials[remapped].name)"])
        }
        return rows
    }

    /// Returns a fog volume's row.
    ///
    /// - Parameters:
    ///   - index: The fog's index.
    ///   - fog: The fog.
    /// - Returns: The row.
    private static func fogRow(_ index: Int, _ fog: WorldFog) -> [String] {
        let colour =
            UInt32(fog.colour.x) | UInt32(fog.colour.y) << 8 | UInt32(fog.colour.z) << 16
            | UInt32(fog.colour.w) << 24
        let parameters = fog.parameters
        let fields = [
            "\(index) \(fog.brushIndex) \(spaced(fog.bounds)) \(colour.eightHexadecimalDigits)",
            fog.distanceScale.bits, (parameters?.colour.x ?? 0).bits, (parameters?.colour.y ?? 0).bits,
            (parameters?.depthForOpaque ?? 0).bits, fog.surface == nil ? "0" : "1",
            spaced(fog.surface ?? .zero),
        ]
        return ["fog", fields.joined(separator: " ")]
    }

    /// Returns a surface's rows: its kind and material, then its geometry.
    ///
    /// - Parameters:
    ///   - index: The surface's index.
    ///   - surface: The surface.
    ///   - materials: The registry.
    /// - Returns: The rows.
    private static func surfaceRows(_ index: Int, _ surface: WorldSurface, _ materials: MaterialRegistry) -> [[String]]
    {
        let material = materials[surface.material]
        var rows = [
            [
                "surface",
                "\(index) \(kind(of: surface.shape)) \(material.name) \(material.lightmap.rawIndex) \(surface.fogIndex)",
            ]
        ]
        switch surface.shape {
        case .face(let face):
            let plane = face.plane
            rows.append([
                "face",
                "\(spaced(plane.normal)) \(plane.distance.bits) \(plane.kind.rawValue) \(plane.signBits) "
                    + "\(face.vertices.count) \(face.indexes.count)",
            ])
            rows += face.vertices.map { vertexRow("point", $0) }
            rows.append(indexRow(face.indexes))
        case .grid(let grid):
            rows.append([
                "grid",
                "\(grid.width) \(grid.height) \(spaced(grid.bounds)) \(spaced(grid.localOrigin)) \(grid.meshRadius.bits) "
                    // Stitching leaves every grid's `lodFixed` at 2.
                    + "\(spaced(grid.lodOrigin)) \(grid.lodRadius.bits) 00000002",
            ])
            rows.append(["widtherror", grid.widthLodError.map(\.bits).joined(separator: " ")])
            rows.append(["heighterror", grid.heightLodError.map(\.bits).joined(separator: " ")])
            rows += grid.vertices.map { vertexRow("vertex", $0) }
        case .triangles(let triangles):
            rows.append([
                "triangles", "\(triangles.vertices.count) \(triangles.indexes.count) \(spaced(triangles.bounds))",
            ])
            rows += triangles.vertices.map { vertexRow("vertex", $0) }
            rows.append(indexRow(triangles.indexes))
        case .flare(let flare):
            rows.append(["flare", "\(spaced(flare.origin)) \(spaced(flare.colour)) \(spaced(flare.normal))"])
        case .skipped:
            break
        }
        return rows
    }

    /// Returns a node's row, as id's tree holds it: leaves have contents 0 and no plane or children.
    ///
    /// - Parameters:
    ///   - index: The node's index.
    ///   - node: The node.
    ///   - world: The world.
    /// - Returns: The row.
    private static func nodeRow(_ index: Int, _ node: WorldNode, _ world: RenderWorld) -> [String] {
        let isLeaf = node.planeIndex == nil
        let head =
            isLeaf ? "\(index) 0 -1 0 0" : "\(index) -1 \(node.planeIndex ?? -1) \(node.children.x) \(node.children.y)"
        let mark = isLeaf ? node.markSurfaces.lowerBound : 0
        return ["node", "\(head) \(spaced(node.bounds)) \(node.cluster) \(node.area) \(mark) \(node.parent ?? -1)"]
    }

    /// Returns the rows of one chunk of a tessellated patch.
    ///
    /// - Parameter chunk: The chunk.
    /// - Returns: Its size, its points and its indexes.
    static func chunkRows(_ chunk: PatchChunk) -> [[String]] {
        [["chunk", "\(chunk.vertices.count) \(chunk.indexes.count)"]] + chunk.vertices.map { vertexRow("vertex", $0) }
            + [indexRow(chunk.indexes)]
    }

    /// Returns a vertex's row: position, texture and lightmap coordinates and normal as bits, then its colour.
    ///
    /// - Parameters:
    ///   - label: The row's label.
    ///   - vertex: The vertex.
    /// - Returns: The row.
    static func vertexRow(_ label: String, _ vertex: DrawVertex) -> [String] {
        let colour = [vertex.colour.x, vertex.colour.y, vertex.colour.z, vertex.colour.w].map {
            String(UInt32($0).eightHexadecimalDigits.suffix(2))
        }
        let floats = [
            vertex.position.x, vertex.position.y, vertex.position.z, vertex.texture.x, vertex.texture.y,
            vertex.lightmap.x, vertex.lightmap.y, vertex.normal.x, vertex.normal.y, vertex.normal.z,
        ]
        return [label, floats.map(\.bits).joined(separator: " ") + " " + colour.joined()]
    }

    /// Returns a row of indexes.
    ///
    /// - Parameter indexes: The indexes.
    /// - Returns: The row.
    static func indexRow(_ indexes: [Int32]) -> [String] {
        ["indexes", indexes.map(String.init).joined(separator: " ")]
    }

    /// Returns a vector's components as bits with spaces between.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The text.
    static func spaced(_ vector: Vector3) -> String { "\(vector.x.bits) \(vector.y.bits) \(vector.z.bits)" }

    /// Returns a four-component vector's components as bits with spaces between.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The text.
    static func spaced(_ vector: SIMD4<Float>) -> String {
        "\(vector.x.bits) \(vector.y.bits) \(vector.z.bits) \(vector.w.bits)"
    }

    /// Returns a box's minimum and maximum as bits with spaces between.
    ///
    /// - Parameter bounds: The box.
    /// - Returns: The text.
    static func spaced(_ bounds: Bounds) -> String { "\(spaced(bounds.minimum)) \(spaced(bounds.maximum))" }
}
