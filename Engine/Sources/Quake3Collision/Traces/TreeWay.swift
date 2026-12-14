// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// A part of a trace's way, as it goes down the tree.
struct TreeWay {
    /// The root of the part of the tree that it is in.
    let child: MapNode.Child

    /// Where the part starts.
    let start: Vector3

    /// Where the part ends.
    let end: Vector3

    /// The fraction of the whole way at ``start``.
    let from: Float

    /// The fraction of the whole way at ``end``.
    let to: Float

    /// Returns where the part is after a fraction of it.
    ///
    /// - Parameter fraction: The fraction.
    /// - Returns: The position, and its fraction of the whole way.
    func point(at fraction: Float) -> (position: Vector3, fraction: Float) {
        (start + fraction * (end - start), from + (to - from) * fraction)
    }

    /// Returns the same part of the way in one side of a node.
    ///
    /// - Parameter child: The side.
    /// - Returns: The way.
    func entering(_ child: MapNode.Child) -> TreeWay {
        TreeWay(child: child, start: start, end: end, from: from, to: to)
    }
}
