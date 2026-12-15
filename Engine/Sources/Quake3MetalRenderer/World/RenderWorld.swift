// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Commands
public import Quake3Foundation

/// A map loaded for drawing (`world_t`, `RE_LoadWorldMap` in `tr_bsp.c`).
///
/// Loading follows id's order, because the order materials are registered in decides how they sort: the map's
/// lightmaps become textures, each fog finds its material, each surface finds its material for its light and is
/// copied (patches are tessellated, stitched and given shared level-of-detail errors), then the tree,
/// the brush models, the visibility, the world's remapped materials and the light grid follow. Nothing changes
/// after loading, so every view reads the world at once; the per-view marks live in ``ViewFrontEnd``.
///
/// ```swift
/// let map = try BSPFile(contents: bytes, file: "maps/q3dm1.bsp")
/// let world = try RenderWorld(map: map, name: "maps/q3dm1.bsp", materials: &materials, settings: WorldSettings())
/// let leaf = world.leaf(containing: viewOrigin)
/// ```
public struct RenderWorld: Sendable {
    /// The map's path, such as `maps/q3dm1.bsp`.
    public let name: String

    /// The map's planes.
    public let planes: [Plane]

    /// The surfaces, in the map's order.
    public let surfaces: [WorldSurface]

    /// The surface indexes each leaf lists, which ``WorldNode/markSurfaces`` ranges over.
    public let markSurfaces: [Int]

    /// The decision nodes, then the leaves; the root is the first.
    public let nodes: [WorldNode]

    /// The number of decision nodes at the front of ``nodes``.
    public let decisionNodeCount: Int

    /// The brush models; the first is the world.
    public let submodels: [WorldSubmodel]

    /// The fog volumes; the first is the empty one surfaces without fog use.
    public let fogs: [WorldFog]

    /// The lightmap textures, one for each of the map's lightmaps; empty when lit by vertices.
    public let lightmaps: [TextureHandle]

    /// The lightmaps' texels after the overbright shift, red, green, blue and alpha for each, in the order of
    /// ``lightmaps``.
    public let lightmapImages: [ImageData]

    /// The number of visibility clusters.
    public let clusterCount: Int

    /// The bytes of one cluster's row of visibility bits.
    public let clusterBytes: Int

    /// Each cluster's row of visibility bits, or `nil` when the map has none and everything is visible.
    public let visibility: [UInt8]?

    /// The light grid for lighting entities, or `nil` when the map has none or it doesn't fit the world.
    public let lightGrid: WorldLightGrid?

    /// The messages loading printed, in order.
    public let notices: [ConsoleNotice]

    /// Loads a map for drawing (`RE_LoadWorldMap`).
    ///
    /// - Parameters:
    ///   - map: The parsed BSP file.
    ///   - name: The map's path.
    ///   - materials: The registry, which gains the lightmaps, the map's materials and its remaps.
    ///   - settings: The cvars; the load-time ones are read here only.
    /// - Throws: `EngineError.drop` as id's `ri.Error` does: a fog brush out of range, a bad index in a triangle
    ///   surface, or a damaged image.
    public init(
        map: BSPFile, name: String, materials: inout MaterialRegistry, settings: WorldSettings
    ) throws(EngineError) {
        var loader = WorldLoader(
            map: map, settings: settings, overbrightBits: materials.textures.mappings.overbrightBits)
        self.name = name
        planes = map.planes
        (lightmaps, lightmapImages) = try loader.loadLightmaps(into: &materials)
        fogs = try loader.loadFogs(using: &materials)
        surfaces = try loader.loadSurfaces(using: &materials)
        markSurfaces = map.leafSurfaces
        (nodes, decisionNodeCount) = loader.loadTree()
        submodels = map.models.map {
            WorldSubmodel(bounds: $0.bounds, surfaces: $0.surfaceStart..<($0.surfaceStart + $0.surfaces.count))
        }
        let leafClusters = map.leafs.reduce(0) { max($0, $1.cluster + 1) }
        if map.visibility.bits.isEmpty && map.visibility.clusterCount == 0 {
            (clusterCount, clusterBytes, visibility) = (leafClusters, 0, nil)
        } else {
            clusterCount = map.visibility.clusterCount
            clusterBytes = map.visibility.bytesPerCluster
            visibility = map.visibility.bits
        }
        try loader.applyRemaps(to: &materials)
        lightGrid = loader.loadLightGrid()
        notices = loader.notices
    }

    /// Returns the visibility row of a cluster, or `nil` when every cluster is visible from it (`R_ClusterPVS`).
    ///
    /// - Parameter cluster: The cluster; one outside the map sees everything.
    /// - Returns: ``clusterBytes`` bytes with a bit for each cluster, or `nil`.
    public func visibleClusters(from cluster: Int) -> ArraySlice<UInt8>? {
        guard let visibility, (0..<clusterCount).contains(cluster) else { return nil }
        let start = cluster * clusterBytes
        return visibility[start..<(start + clusterBytes)]
    }

    /// Returns the index of the leaf that holds a point (`R_PointInLeaf`).
    ///
    /// A point on a plane belongs to the back, as id's `d > 0` test puts it.
    ///
    /// - Parameter point: The point, in world units.
    /// - Returns: An index into ``nodes``.
    public func leaf(containing point: Vector3) -> Int {
        var index = 0
        while let planeIndex = nodes[index].planeIndex {
            let plane = planes[planeIndex]
            let distance = point.dot(plane.normal) - plane.distance
            index = distance > 0 ? nodes[index].children[0] : nodes[index].children[1]
        }
        return index
    }
}

/// The light grid of a world, shifted for overbright (`lightGridData` and its sizes in `world_t`).
///
/// Each point has 8 bytes: the ambient red, green and blue, the directed red, green and blue, then the
/// direction's latitude and longitude as fractions of a turn in 256ths. Points run along x, then y, then z.
public struct WorldLightGrid: Equatable, Sendable {
    /// The position of the first point, in world units.
    public let origin: Vector3

    /// The distance between points along each axis, in world units.
    public let cellSize: Vector3

    /// The reciprocal of ``cellSize``, as id computes it in single precision.
    public let inverseCellSize: Vector3

    /// The number of points along each axis.
    public let size: SIMD3<Int>

    /// The shifted bytes, 8 for each point.
    public let samples: [UInt8]

    /// Returns the byte at an offset into ``samples``, or 0 past either end.
    ///
    /// id's trilinear filter reads one step past the last point of each axis; what lies there in id's memory is
    /// not the grid's, and the port reads zeros, which the filter skips as unlit.
    ///
    /// - Parameter offset: The offset in bytes.
    /// - Returns: The byte.
    public func byte(at offset: Int) -> UInt8 { samples.indices.contains(offset) ? samples[offset] : 0 }
}
