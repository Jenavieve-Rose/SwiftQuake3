// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The rows `Reference/id/assets_view.c` writes for a view and a light sample, made from the port's values.
///
/// ```swift
/// let rows = ViewRows.rows(of: rendered, frontEnd: frontEnd, world: world)
/// ```
enum ViewRows {
    /// Returns a view's rows: its parameters, its visible leaves and its sorted draw surfaces.
    ///
    /// - Parameters:
    ///   - view: The rendered view.
    ///   - frontEnd: The front end, which holds the draw surfaces and the leaves' marks.
    ///   - world: The world, or `nil`.
    /// - Returns: The rows.
    static func rows(of view: RenderedView, frontEnd: ViewFrontEnd, world: RenderWorld?) -> [[String]] {
        let parameters = view.parameters
        let head = [
            "0 \(view.cluster) \(parameters.farDistance.bits)", WorldRows.spaced(parameters.visibleBounds),
            "\(view.lights.count) \(view.draws.count)",
        ]
        var rows = [["viewparms", head.joined(separator: " ")]]
        let leaves = world.map { frontEnd.visibleLeaves(in: $0) } ?? []
        rows.append(["leaves", leaves.map(String.init).joined(separator: " ")])
        // Every nodraw patch shares id's one `skipData`, so the capture names each by the first that has it.
        let firstSkipped = world?.surfaces.firstIndex { if case .skipped = $0.shape { true } else { false } }
        for surface in frontEnd.drawSurfaces[view.draws] {
            let source =
                switch surface.source {
                case .world(let index):
                    if case .skipped = world?.surfaces[index].shape, let firstSkipped {
                        "world \(firstSkipped)"
                    } else {
                        "world \(index)"
                    }
                case .entity: "entity 0"
                case .polygon(let index): "poly \(index)"
                }
            rows.append(["draw", "\(surface.key.packed.eightHexadecimalDigits) \(source)"])
        }
        return rows
    }

    /// Returns a light's row: ambient, directed and direction as bits.
    ///
    /// - Parameters:
    ///   - label: The row's label.
    ///   - light: The light.
    /// - Returns: The row.
    static func lightRow(_ label: String, _ light: EntityLight) -> [String] {
        [
            label,
            [light.ambient, light.directed, light.direction].map(WorldRows.spaced).joined(separator: " "),
        ]
    }
}
