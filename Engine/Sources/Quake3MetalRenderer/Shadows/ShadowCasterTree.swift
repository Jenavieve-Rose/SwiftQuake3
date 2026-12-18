// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
import simd

/// A tree of boxes over the casting surfaces of ``ShadowCasters``, which finds the surfaces a ray segment passes
/// near without looking at every one.
///
/// ``ShadowCasters`` builds it once, when a map loads, from its ``ShadowCasters/surfaces``. Each node holds the box
/// around everything under it; a leaf names up to ``leafSize`` surfaces through ``order``. The tree splits a node's
/// surfaces in half along the longest side of the box around their centres, so it is balanced. It changes no answer:
/// ``ShadowCasters/firstHit(from:along:within:)`` visits every surface the old scan of all surfaces would have
/// tested and hit, and breaks a tie between equal distances in the scan's order.
///
/// ```swift
/// let tree = ShadowCasterTree(surfaces: casters.surfaces)
/// tree.visit(from: origin, along: direction, within: 512, margin: 1) { surface in …; return 512 }
/// ```
public struct ShadowCasterTree: Sendable {
    /// One node: its box and either its two children or its surfaces.
    struct Node: Sendable {
        /// The box around every surface under the node, in world units.
        var bounds: Bounds

        /// The first child's index in ``ShadowCasterTree/nodes`` (the second is the next) when ``count`` is 0;
        /// otherwise the leaf's first position in ``ShadowCasterTree/order``.
        var first: Int32

        /// The number of surfaces in the leaf, or 0 for a node with children.
        var count: Int32
    }

    /// The most surfaces a leaf holds.
    static let leafSize = 4

    /// The nodes, the root first; empty when there are no surfaces.
    private(set) var nodes: [Node] = []

    /// Indexes in ``ShadowCasters/surfaces``, arranged so that each leaf's surfaces are side by side.
    private(set) var order: [Int32] = []

    /// Creates the tree over `surfaces`.
    ///
    /// - Parameter surfaces: The casting surfaces, as ``ShadowCasters`` keeps them.
    /// - Complexity: O(*n* log² *n*) in the surfaces.
    public init(surfaces: [ShadowCasters.Surface]) {
        guard !surfaces.isEmpty else { return }
        order = (0..<Int32(surfaces.count)).map { $0 }
        let centres = surfaces.map { ($0.bounds.minimum + $0.bounds.maximum) / 2 }
        nodes.reserveCapacity(2 * surfaces.count / Self.leafSize + 1)
        nodes.append(Node(bounds: .empty, first: 0, count: 0))
        build(node: 0, range: 0..<surfaces.count, surfaces: surfaces, centres: centres)
    }

    /// Fills in node `node` for the surfaces at `range` in ``order``, and builds its children.
    ///
    /// - Parameters:
    ///   - node: The node's index in ``nodes``, already appended.
    ///   - range: The positions in ``order`` of the node's surfaces.
    ///   - surfaces: The casting surfaces.
    ///   - centres: The centre of each surface's box, by surface index.
    private mutating func build(
        node: Int, range: Range<Int>, surfaces: [ShadowCasters.Surface], centres: [Vector3]
    ) {
        var box = Bounds.empty
        var spread = Bounds.empty
        for position in range {
            let surface = Int(order[position])
            box.insert(surfaces[surface].bounds.minimum)
            box.insert(surfaces[surface].bounds.maximum)
            spread.insert(centres[surface])
        }
        nodes[node].bounds = box
        guard range.count > Self.leafSize else {
            nodes[node].first = Int32(range.lowerBound)
            nodes[node].count = Int32(range.count)
            return
        }
        let size = spread.maximum - spread.minimum
        let axis = size.x >= size.y && size.x >= size.z ? 0 : (size.y >= size.z ? 1 : 2)
        order[range].sort { centres[Int($0)][axis] < centres[Int($1)][axis] }
        let middle = range.lowerBound + range.count / 2
        let child = nodes.count
        nodes[node].first = Int32(child)
        nodes[node].count = 0
        nodes.append(Node(bounds: .empty, first: 0, count: 0))
        nodes.append(Node(bounds: .empty, first: 0, count: 0))
        build(node: child, range: range.lowerBound..<middle, surfaces: surfaces, centres: centres)
        build(node: child + 1, range: middle..<range.upperBound, surfaces: surfaces, centres: centres)
    }

    /// Calls `body` with each surface whose leaf box a ray segment passes through, widened by `margin`.
    ///
    /// `body` returns the segment's length from then on, so a caller that has found a hit can shorten it to the
    /// hit's distance and skip what lies beyond. Surfaces come in no particular order.
    ///
    /// - Parameters:
    ///   - origin: The segment's start, in world units.
    ///   - direction: The segment's direction, a unit vector.
    ///   - maximum: The segment's length at the start, in world units.
    ///   - margin: How far to widen every box on each side, in world units.
    ///   - body: Called with an index in ``ShadowCasters/surfaces``; returns the segment's length from then on.
    func visit(
        from origin: Vector3, along direction: Vector3, within maximum: Float, margin: Float,
        _ body: (Int) -> Float
    ) {
        var length = maximum
        guard !nodes.isEmpty else { return }
        var stack: [Int32] = [0]
        stack.reserveCapacity(64)
        while let index = stack.popLast() {
            let node = nodes[Int(index)]
            guard
                Self.segment(from: origin, along: direction, within: length, meets: node.bounds, margin: margin)
            else { continue }
            if node.count > 0 {
                for position in Int(node.first)..<Int(node.first + node.count) {
                    length = body(Int(order[position]))
                }
            } else {
                stack.append(node.first + 1)
                stack.append(node.first)
            }
        }
    }

    /// Returns `true` if a ray segment passes through `box` widened by `margin`; otherwise, `false`.
    ///
    /// The slab test: the segment is clipped by each axis's pair of planes in turn.
    ///
    /// - Parameters:
    ///   - origin: The segment's start, in world units.
    ///   - direction: The segment's direction, a unit vector.
    ///   - maximum: The segment's length, in world units.
    ///   - box: The box, in world units.
    ///   - margin: How far to widen the box on every side, in world units.
    /// - Returns: Whether the segment meets the widened box.
    static func segment(
        from origin: Vector3, along direction: Vector3, within maximum: Float, meets box: Bounds, margin: Float
    ) -> Bool {
        let low = box.minimum - Vector3(repeating: margin)
        let high = box.maximum + Vector3(repeating: margin)
        var near: Float = 0
        var far = maximum
        for axis in 0..<3 {
            let start = origin[axis]
            let step = direction[axis]
            if abs(step) < 1e-12 {
                guard start >= low[axis], start <= high[axis] else { return false }
                continue
            }
            let first = (low[axis] - start) / step
            let second = (high[axis] - start) / step
            near = max(near, min(first, second))
            far = min(far, max(first, second))
            guard near <= far else { return false }
        }
        return true
    }
}
