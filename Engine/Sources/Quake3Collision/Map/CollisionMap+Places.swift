// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Foundation

/// The leafs that a box touches (`leafList_t`, `cm_local.h`).
///
/// Keep one and pass it to ``CollisionMap/findLeafs(touching:into:)`` again and again, so that its memory is used
/// again.
///
/// ```swift
/// var list = LeafList(limit: 128)
/// map.findLeafs(touching: entityBounds, into: &list)
/// ```
public struct LeafList: Equatable, Sendable {
    /// The largest number of leafs the list takes.
    public let limit: Int

    /// The first leafs found, ``limit`` at most, as indexes into ``CollisionMap/leafs``.
    public private(set) var leafs: [Int] = []

    /// The last leaf found that is in a cluster, whether or not it is in the list, or 0 for none.
    public private(set) var last = 0

    /// The parts of the tree that are still to be searched, none between searches.
    fileprivate var waiting: [MapNode.Child] = []

    /// Creates an empty list with the memory for all it can take.
    ///
    /// - Parameter limit: The largest number of leafs it takes.
    public init(limit: Int) {
        self.limit = limit
        leafs.reserveCapacity(limit)
    }

    /// Makes room for following a tree.
    ///
    /// - Parameter depth: The tree's depth.
    mutating func reserve(depth: Int) { waiting.reserveCapacity(depth) }

    /// Takes everything off the list.
    fileprivate mutating func removeAll() {
        leafs.removeAll(keepingCapacity: true)
        last = 0
    }

    /// Adds a leaf when there is room (`CM_StoreLeafs`, `cm_test.c`).
    ///
    /// - Parameters:
    ///   - leaf: The leaf's index.
    ///   - isInCluster: A Boolean value that indicates whether the leaf is in a cluster.
    fileprivate mutating func insert(_ leaf: Int, isInCluster: Bool) {
        if isInCluster { last = leaf }
        if leafs.count < limit { leafs.append(leaf) }
    }
}

extension CollisionMap {
    /// Returns the leaf that a point is in (`CM_PointLeafnum`, `cm_test.c`).
    ///
    /// ```swift
    /// let area = map.leafs[map.leafIndex(at: eye)].area
    /// ```
    ///
    /// - Parameter point: The point.
    /// - Returns: The leaf's index in ``leafs``.
    /// - Complexity: O(*d*), where *d* is the depth of the tree.
    public func leafIndex(at point: Vector3) -> Int {
        var child = MapNode.Child.node(0)
        while case .node(let index) = child {
            let plane = planes[nodes[index].planeIndex]
            child = plane.height(of: point) < 0 ? nodes[index].back : nodes[index].front
        }
        guard case .leaf(let leaf) = child else { return 0 }
        return leaf
    }

    /// Lists the leafs that a box touches (`CM_BoxLeafnums`, `cm_test.c`).
    ///
    /// ```swift
    /// map.findLeafs(touching: entityBounds, into: &list)
    /// for leaf in list.leafs { link(entity, to: map.leafs[leaf].cluster) }
    /// ```
    ///
    /// - Parameters:
    ///   - box: The box, in world units.
    ///   - list: The list, which loses what it had.
    public func findLeafs(touching box: Bounds, into list: inout LeafList) {
        list.removeAll()
        list.waiting.append(.node(0))
        // id follows the tree by recursion (`CM_BoxLeafnums_r`). The order is the same: the front of a plane first.
        while let child = list.waiting.popLast() {
            switch child {
            case .leaf(let leaf): list.insert(leaf, isInCluster: leafs[leaf].cluster != -1)
            case .node(let index):
                let node = nodes[index]
                let sides = planes[node.planeIndex].sides(of: box)
                if sides != .front { list.waiting.append(node.back) }
                if sides != .back { list.waiting.append(node.front) }
            }
        }
    }

    /// Returns what fills the place a point is in (`CM_PointContents`, `cm_test.c`).
    ///
    /// ```swift
    /// let isUnderWater = map.contents(at: eye).contains(.water)
    /// ```
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: What to look in. A capsule counts as its box, where id stops the game.
    /// - Returns: The contents of every solid the point is in, its surface included.
    public func contents(at point: Vector3, in model: ClipModel = .world) -> ContentFlags {
        let leaf: CollisionLeaf
        switch model {
        case .world: leaf = leafs[leafIndex(at: point)]
        case .submodel(let part): leaf = submodels[part.index].leaf
        case .box(let bounds), .capsule(let bounds):
            let isOutside = any(point .> bounds.maximum) || any(point .< bounds.minimum)
            return isOutside ? [] : .body
        }
        var contents: ContentFlags = []
        for entry in leaf.brushes {
            let brush = brushes[leafBrushes[entry]]
            let isInside = brush.sides.allSatisfy { !(point.dot(sides[$0].plane.normal) > sides[$0].plane.distance) }
            if isInside { contents.formUnion(brush.contents) }
        }
        return contents
    }

    /// Returns what fills the place a point is in, for a model that isn't where the map has it
    /// (`CM_TransformedPointContents`, `cm_test.c`).
    ///
    /// ```swift
    /// let contents = map.contents(at: eye, in: water, placement: ModelPlacement(origin: water.origin))
    /// ```
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: What to look in.
    ///   - placement: Where the model is.
    /// - Returns: The contents of every solid the point is in, its surface included.
    public func contents(at point: Vector3, in model: ClipModel, placement: ModelPlacement) -> ContentFlags {
        let local = point - placement.origin
        return contents(at: placement.rotation(of: model)?.components(of: local) ?? local, in: model)
    }

    /// Returns whether a cluster can be seen from another (`CM_ClusterPVS`, `cm_test.c`).
    ///
    /// ```swift
    /// if map.canSee(playerCluster, from: eyeCluster) { send(player) }
    /// ```
    ///
    /// - Parameters:
    ///   - cluster: The cluster to look for. One the map doesn't have is never seen.
    ///   - viewer: The cluster to look from. One the map doesn't have sees what cluster 0 sees, as for id.
    /// - Returns: `true` when some part of one can see some part of the other, or when the map doesn't say.
    public func canSee(_ cluster: Int, from viewer: Int) -> Bool {
        guard (0..<clusterCount).contains(cluster) else { return false }
        guard !visibility.bits.isEmpty else { return true }
        let row = (0..<clusterCount).contains(viewer) ? viewer : 0
        return visibility.bits[row * visibility.bytesPerCluster + (cluster >> 3)] & (1 << (cluster & 7)) != 0
    }
}

extension Plane {
    /// Returns how far a point is in front of the plane, with one subtraction where the plane is axial.
    ///
    /// - Parameter point: The point.
    /// - Returns: The distance in world units, negative behind the plane.
    func height(of point: Vector3) -> Float {
        kind == .nonAxial ? normal.dot(point) - distance : point[Int(kind.rawValue)] - distance
    }
}
