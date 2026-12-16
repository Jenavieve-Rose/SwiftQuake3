// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3TestSupport

@testable import Quake3MetalRenderer

extension WorldReplay {
    /// Returns the rows of a `markfragments` step: the fragments a mark makes on the loaded world, written as
    /// `Reference/id/assets_view.c` writes id's `R_MarkFragments`.
    ///
    /// The step holds the number of corners, the corners, the projection, and the most points and fragments
    /// to return. The rows are `marks` with the fragment and point counts, then a `mark` row for each fragment:
    /// its first point, its point count and its points as bit patterns.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, or none without a world.
    func markFragments(_ step: ReferenceTrace.Step) -> [[String]] {
        guard let world, let registry = materials.registry else { return [] }
        let count = step.number(0)
        let corners = (0..<count).map { Self.vector(step, at: 1 + 3 * $0) }
        var projector = MarkProjector(world: world, materials: registry)
        let (points, fragments) = projector.fragments(
            of: corners, projection: Self.vector(step, at: 1 + 3 * count),
            maximumPoints: step.number(4 + 3 * count), maximumFragments: step.number(5 + 3 * count))
        let total = fragments.last.map { $0.firstPoint + $0.pointCount } ?? 0
        return [["marks", "\(fragments.count) \(total)"]]
            + fragments.map { fragment in
                let range = Int(fragment.firstPoint)..<Int(fragment.firstPoint + fragment.pointCount)
                let bits = points[range].flatMap { [$0.x, $0.y, $0.z] }.map(\.bitPattern.eightHexadecimalDigits)
                return ["mark", (["\(fragment.firstPoint)", "\(fragment.pointCount)"] + bits).joined(separator: " ")]
            }
    }
}
