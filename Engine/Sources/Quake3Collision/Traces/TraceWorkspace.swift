// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The scratch memory of one trace after another (`checkcount`, `cm_local.h`, and the arrays that `cm_trace.c` and
/// `cm_patch.c` keep on the stack).
///
/// id marks the solids it has tested in the map itself, so only one trace can run at a time. Here every task has a
/// workspace of its own, and the map never changes. A workspace holds no results, and the same one serves any map:
/// it takes memory for a map at the first trace and none afterwards.
///
/// ```swift
/// var workspace = TraceWorkspace()
/// for query in queries { results.append(map.trace(query, using: &workspace)) }
/// ```
public struct TraceWorkspace: ~Copyable, Sendable {
    /// Where a point's way crosses a curve's plane.
    struct PlaneCrossing {
        /// A Boolean value that indicates whether the start is in front of the plane.
        let startsInFront: Bool

        /// The part of the way to the plane, or ``never``.
        let fraction: Float

        /// The fraction of a way that doesn't cross the plane ahead of its start.
        static let never: Float = 99999
    }

    /// The number of leafs that a position test looks in (`MAX_POSITION_LEAFS`, `cm_trace.c`).
    private static let maximumPositionLeafCount = 1024

    /// The number of traces so far.
    private var traceNumber = 0

    /// For each solid of the map, the last trace that tested it.
    private var brushTraces: [Int] = []

    /// For each curve of the map, the last trace that tested it.
    private var patchTraces: [Int] = []

    /// The leafs of a position test.
    var leafs = LeafList(limit: maximumPositionLeafCount)

    /// Where a point's way crosses the planes of one curve.
    var crossings: [PlaneCrossing] = []

    /// The parts of the tree that the trace has still to go through, the next one last.
    var waiting: [TreeWay] = []

    /// Creates a workspace without memory for any map yet.
    public init() {}

    /// Forgets which solids have been tested, and makes room for a map.
    ///
    /// - Parameter map: The map of the next trace.
    mutating func begin(_ map: CollisionMap) {
        traceNumber += 1
        if brushTraces.count < map.brushes.count {
            brushTraces = Array(repeating: 0, count: map.brushes.count)
        }
        if patchTraces.count < map.patches.count {
            patchTraces = Array(repeating: 0, count: map.patches.count)
        }
        crossings.reserveCapacity(map.largestPatchPlaneCount)
        // One more than the depth: a node is replaced by its two sides.
        waiting.removeAll(keepingCapacity: true)
        waiting.reserveCapacity(map.treeDepth + 1)
        leafs.reserve(depth: map.treeDepth + 1)
    }

    /// Returns whether this trace meets a solid for the first time, and marks it.
    ///
    /// - Parameter brush: The solid's index.
    /// - Returns: `false` when the trace has tested the solid in another leaf.
    mutating func visitBrush(_ brush: Int) -> Bool {
        guard brushTraces[brush] != traceNumber else { return false }
        brushTraces[brush] = traceNumber
        return true
    }

    /// Returns whether this trace meets a curve for the first time, and marks it.
    ///
    /// - Parameter patch: The curve's index.
    /// - Returns: `false` when the trace has tested the curve in another leaf.
    mutating func visitPatch(_ patch: Int) -> Bool {
        guard patchTraces[patch] != traceNumber else { return false }
        patchTraces[patch] = traceNumber
        return true
    }
}
