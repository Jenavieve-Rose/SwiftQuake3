// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// A map as things collide with it (`clipMap_t`, `cm_local.h`).
///
/// It never changes, so any number of tasks can trace through one at the same time, each with a
/// ``TraceWorkspace`` of its own. What does change while a game runs, the doors between areas, is in
/// ``AreaConnections``.
///
/// ```swift
/// let map = try CollisionMap(try assets.map(at: "maps/q3dm1.bsp"))
/// var workspace = TraceWorkspace()
/// let query = TraceQuery(start: eye, end: target, mask: .solid)
/// if map.trace(query, using: &workspace).fraction == 1 { shoot() }
/// ```
public struct CollisionMap: Sendable {
    /// The largest number of nodes between the root and a leaf, both ends of the tree included.
    ///
    /// It is the room that following the tree takes at most. In id's maps it is 75 or less.
    let treeDepth: Int

    /// The checksum of the map's file, by which a server and its clients check that they have the same one.
    public let checksum: UInt32

    /// The regions at the ends of the tree.
    public let leafs: [CollisionLeaf]

    /// The solids.
    public let brushes: [CollisionBrush]

    /// The solids' sides.
    public let sides: [CollisionSide]

    /// The curved surfaces, in the order of the file.
    public let patches: [CollisionPatch]

    /// The number of groups of leafs that are seen together.
    public let clusterCount: Int

    /// The number of areas that doors divide the map into.
    public let areaCount: Int

    /// The planes that ``nodes`` refer to.
    let planes: [Plane]

    /// The tree that divides the world, from its root at index 0.
    let nodes: [MapNode]

    /// The solids of each leaf and model, as indexes into ``brushes``.
    let leafBrushes: [Int]

    /// The curves of each leaf and model, as indexes into ``patches``.
    let leafPatches: [Int]

    /// The world at index 0, then the parts that move.
    let submodels: [CollisionSubmodel]

    /// Which clusters can see each other.
    let visibility: MapVisibility

    /// The largest number of planes that one curve has.
    let largestPatchPlaneCount: Int

    /// Works out what to collide with from a map (`CM_LoadMap`, `cm_load.c`).
    ///
    /// - Parameter file: The map.
    /// - Throws: `EngineError.drop(_:)` when a curve is too complicated.
    /// - Complexity: O(*n*), where *n* is the size of the map. Most of the time goes to the curves.
    public init(_ file: BSPFile) throws(EngineError) {
        treeDepth = Self.treeDepth(of: file)
        checksum = file.checksum
        planes = file.planes
        nodes = file.nodes
        sides = file.brushSides.map { side in
            CollisionSide(
                plane: file.planes[side.planeIndex], surfaceFlags: file.materials[side.materialIndex].surfaceFlags)
        }
        brushes = file.brushes.map { CollisionBrush($0, in: file) }
        patches = try Self.patches(of: file)
        largestPatchPlaneCount = patches.map(\.collider.planes.count).max() ?? 0
        visibility = file.visibility
        // Without a visibility lump the leafs decide how many clusters there are.
        let highestCluster = file.leafs.map(\.cluster).max() ?? -1
        clusterCount = file.visibility.bits.isEmpty ? max(highestCluster + 1, 0) : file.visibility.clusterCount
        areaCount = (file.leafs.map(\.area).max() ?? -1) + 1
        let lists = LeafContents(of: file, patches: patches)
        leafs = file.leafs.map { leaf in
            CollisionLeaf(
                cluster: leaf.cluster, area: leaf.area, brushes: leaf.brushes,
                patches: lists.patchEntries(ofLeafSurfaces: leaf.surfaces))
        }
        submodels = file.models.map { model in
            CollisionSubmodel(
                bounds: Bounds(minimum: model.bounds.minimum - 1, maximum: model.bounds.maximum + 1),
                leaf: CollisionLeaf(
                    cluster: 0, area: 0, brushes: lists.brushEntries(of: model.brushes),
                    patches: lists.patchEntries(of: model.surfaces)))
        }
        leafBrushes = lists.brushes
        leafPatches = lists.patches
    }

    /// Returns the largest number of nodes between a map's root and a leaf.
    ///
    /// - Parameter file: The map, whose tree reaches no node twice.
    /// - Returns: The number of nodes.
    private static func treeDepth(of file: BSPFile) -> Int {
        var deepest = 0
        var waiting = [(node: 0, depth: 1)]
        while let (index, depth) = waiting.popLast() {
            deepest = max(deepest, depth)
            for case .node(let child) in [file.nodes[index].front, file.nodes[index].back] {
                waiting.append((child, depth + 1))
            }
        }
        return deepest
    }

    /// Makes the colliders of a map's curved surfaces (`CMod_LoadPatches`, `cm_load.c`).
    ///
    /// - Parameter file: The map.
    /// - Returns: The curves in the order of the file.
    /// - Throws: `EngineError.drop(_:)` when one is too complicated.
    private static func patches(of file: BSPFile) throws(EngineError) -> [CollisionPatch] {
        var patches: [CollisionPatch] = []
        for (index, surface) in file.surfaces.enumerated() {
            guard case .patch(let width, let height) = surface.kind else { continue }
            let material = file.materials[surface.materialIndex]
            patches.append(
                CollisionPatch(
                    surfaceIndex: index, contents: material.contents, surfaceFlags: material.surfaceFlags,
                    collider: try PatchCollider(
                        width: width, height: height, points: file.vertices[surface.vertices].map(\.position))))
        }
        return patches
    }

    /// The number of models: the world and the parts that move (`CM_NumInlineModels`, `cm_load.c`).
    public var modelCount: Int { submodels.count }

    /// Returns a model of the map (`CM_InlineModel`, `cm_load.c`).
    ///
    /// ```swift
    /// let door = try map.model(at: 3)  // the entity's `model` is `*3`
    /// ```
    ///
    /// - Parameter index: The model's number. 0 is the world.
    /// - Returns: The model.
    /// - Throws: `EngineError.drop(_:)` when the map has no such model.
    public func model(at index: Int) throws(EngineError) -> ClipModel {
        guard submodels.indices.contains(index) else { throw .drop("CM_InlineModel: bad number") }
        return index == 0 ? .world : .submodel(ClipModel.Submodel(index: index))
    }

    /// Returns the box round a model (`CM_ModelBounds`, `cm_load.c`).
    ///
    /// ```swift
    /// let world = map.bounds(of: .world)
    /// ```
    ///
    /// - Parameter model: The model.
    /// - Returns: The box in world units, one unit larger on every side than in the file for parts of the map.
    public func bounds(of model: ClipModel) -> Bounds {
        switch model {
        case .world: submodels[0].bounds
        case .submodel(let part): submodels[part.index].bounds
        case .box(let bounds), .capsule(let bounds): bounds
        }
    }
}

extension CollisionBrush {
    /// Takes a solid from a map (`CMod_LoadBrushes`, `cm_load.c`).
    ///
    /// - Parameters:
    ///   - brush: The solid.
    ///   - file: The map.
    fileprivate init(_ brush: MapBrush, in file: BSPFile) {
        sides = brush.sides
        contents = file.materials[brush.materialIndex].contents
        var bounds = Bounds(minimum: .zero, maximum: .zero)
        let first = brush.sides.lowerBound
        for axis in 0..<3 {
            bounds.minimum[axis] = -file.planes[file.brushSides[first + axis * 2].planeIndex].distance
            bounds.maximum[axis] = file.planes[file.brushSides[first + axis * 2 + 1].planeIndex].distance
        }
        self.bounds = bounds
    }
}

/// The lists that leafs and models refer to, while a map is loaded.
///
/// Both start with what the file's leafs list, and go on with every solid and every curve once, for the models. The
/// leafs of a file can share entries, so nothing is copied for each leaf.
private struct LeafContents {
    /// The solids, as indexes into the map's.
    let brushes: [Int]

    /// The curves, as indexes into the map's.
    let patches: [Int]

    /// The number of solids that the file's leafs list.
    private let leafBrushCount: Int

    /// The number of curves among the first leaf surfaces of the file, for every number of them.
    private let leafPatchCounts: [Int]

    /// The same for the surfaces of the file, after all those of the leafs.
    private let patchCounts: [Int]

    /// Makes the lists of a map.
    ///
    /// - Parameters:
    ///   - file: The map.
    ///   - patches: Its curves.
    init(of file: BSPFile, patches: [CollisionPatch]) {
        brushes = file.leafBrushes + Array(file.brushes.indices)
        leafBrushCount = file.leafBrushes.count
        var indexes = [Int?](repeating: nil, count: file.surfaces.count)
        for (index, patch) in patches.enumerated() { indexes[patch.surfaceIndex] = index }
        var entries: [Int] = []
        var counts = [0]
        for surface in file.leafSurfaces {
            if let index = indexes[surface] { entries.append(index) }
            counts.append(entries.count)
        }
        leafPatchCounts = counts
        counts = [entries.count]
        for index in indexes {
            if let index { entries.append(index) }
            counts.append(entries.count)
        }
        patchCounts = counts
        self.patches = entries
    }

    /// Returns the entries of a model's solids.
    ///
    /// - Parameter range: The solids in the file.
    /// - Returns: The entries in ``brushes``.
    func brushEntries(of range: Range<Int>) -> Range<Int> {
        range.lowerBound + leafBrushCount..<range.upperBound + leafBrushCount
    }

    /// Returns the entries of a model's curves.
    ///
    /// - Parameter range: The model's surfaces in the file.
    /// - Returns: The entries in ``patches``.
    func patchEntries(of range: Range<Int>) -> Range<Int> {
        patchCounts[range.lowerBound]..<patchCounts[range.upperBound]
    }

    /// Returns the entries of a leaf's curves.
    ///
    /// - Parameter range: The leaf's entries in the file's list of surfaces.
    /// - Returns: The entries in ``patches``.
    func patchEntries(ofLeafSurfaces range: Range<Int>) -> Range<Int> {
        leafPatchCounts[range.lowerBound]..<leafPatchCounts[range.upperBound]
    }
}
