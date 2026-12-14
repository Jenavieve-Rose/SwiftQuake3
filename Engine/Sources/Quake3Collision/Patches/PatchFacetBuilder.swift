// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Makes the facets of a curved surface from its points (`CM_PatchCollideFromGrid`, `cm_patch.c`).
///
/// Four neighbouring points are a cell. A cell is one facet when it is flat, and two triangles when it isn't.
/// Where a neighbour's plane bounds a facet, the facet uses it. At a flat seam or an open edge it gets a plane at
/// right angles to itself instead.
///
/// ```swift
/// var builder = PatchFacetBuilder(grid: grid)
/// try builder.build()
/// ```
struct PatchFacetBuilder {
    /// The planes of a cell's two triangles, either `nil` when its points lie on one line.
    private typealias CellPlanes = (first: Int?, second: Int?)

    /// A side of a cell, or the line that divides it.
    private enum Edge {
        /// The side in the first row.
        case top

        /// The side in the last column.
        case right

        /// The side in the last row.
        case bottom

        /// The side in the first column.
        case left

        /// The diagonal, seen from the first triangle.
        case firstDiagonal

        /// The diagonal, seen from the second triangle.
        case secondDiagonal
    }

    /// The planes the four sides of a cell give its facets.
    private struct CellBorders {
        /// The plane at ``Edge/top``.
        var top: Int?

        /// The plane at ``Edge/right``.
        var right: Int?

        /// The plane at ``Edge/bottom``.
        var bottom: Int?

        /// The plane at ``Edge/left``.
        var left: Int?
    }

    /// The points.
    private let grid: PatchGrid

    /// Every cell's planes, column by column.
    private var cells: [CellPlanes] = []

    /// The planes found so far.
    var planes = PatchPlaneList()

    /// The facets made so far.
    private(set) var facets: [PatchFacet] = []

    /// The borders of ``facets``.
    private(set) var borders: [PatchBorder] = []

    /// Creates a builder that has made nothing yet.
    ///
    /// - Parameter grid: The points.
    init(grid: PatchGrid) { self.grid = grid }

    /// Makes every facet.
    ///
    /// - Throws: `EngineError.drop(_:)` when the surface needs too many planes or facets.
    mutating func build() throws(EngineError) {
        for column in 0..<grid.width - 1 {
            for row in 0..<grid.height - 1 {
                let corners = corners(column, row)
                cells.append(
                    (
                        first: try planes.index(through: corners[0], corners[1], corners[2]),
                        second: try planes.index(through: corners[2], corners[3], corners[0])
                    ))
            }
        }
        for column in 0..<grid.width - 1 {
            for row in 0..<grid.height - 1 { try addCell(column, row) }
        }
    }

    /// Returns a cell's points: the first column's and the second's of its first row, then back along the next.
    ///
    /// - Parameters:
    ///   - column: The cell's column.
    ///   - row: The cell's row.
    /// - Returns: Four points in order round the cell. The diagonal goes from the first to the third.
    private func corners(_ column: Int, _ row: Int) -> [Vector3] {
        [
            grid.columns[column][row], grid.columns[column + 1][row], grid.columns[column + 1][row + 1],
            grid.columns[column][row + 1],
        ]
    }

    /// Returns a cell's planes.
    ///
    /// - Parameters:
    ///   - column: The cell's column.
    ///   - row: The cell's row.
    /// - Returns: The planes of its two triangles.
    private func cell(_ column: Int, _ row: Int) -> CellPlanes { cells[column * (grid.height - 1) + row] }

    /// Adds the facets of one cell.
    ///
    /// - Parameters:
    ///   - column: The cell's column.
    ///   - row: The cell's row.
    /// - Throws: `EngineError.drop(_:)` when the surface needs too many planes or facets.
    private mutating func addCell(_ column: Int, _ row: Int) throws(EngineError) {
        let cell = cell(column, row)
        let sides = try cellBorders(column, row)
        let corners = corners(column, row)
        try checkFacetCount()
        if cell.first == cell.second {
            // Without a plane the cell is a line or a point.
            guard let plane = cell.first else { return }
            return try addFacet(on: plane, sides: [sides.top, sides.right, sides.bottom, sides.left], corners: corners)
        }
        var diagonal = cell.second ?? sides.bottom
        if diagonal == nil { diagonal = try edgePlane(.firstDiagonal, column, row) }
        try addFacet(on: cell.first, sides: [sides.top, sides.right, diagonal], corners: Array(corners[0...2]))
        try checkFacetCount()
        diagonal = cell.first ?? sides.top
        if diagonal == nil { diagonal = try edgePlane(.secondDiagonal, column, row) }
        try addFacet(
            on: cell.second, sides: [sides.bottom, sides.left, diagonal], corners: [corners[2], corners[3], corners[0]])
    }

    /// Checks that there is room for another facet.
    ///
    /// - Throws: `EngineError.drop(_:)` when there isn't.
    private func checkFacetCount() throws(EngineError) {
        guard facets.count < PatchCollider.maximumFacetCount else { throw .drop("MAX_FACETS") }
    }

    /// Returns the planes at a cell's four sides, in id's order, because each may add one.
    ///
    /// - Parameters:
    ///   - column: The cell's column.
    ///   - row: The cell's row.
    /// - Returns: The planes.
    /// - Throws: `EngineError.drop(_:)` when the surface needs too many planes.
    private mutating func cellBorders(_ column: Int, _ row: Int) throws(EngineError) -> CellBorders {
        let cell = cell(column, row)
        let (lastColumn, lastRow) = (grid.width - 2, grid.height - 2)
        var borders = CellBorders()
        let above = row > 0 ? row - 1 : grid.wrapsHeight ? lastRow : nil
        borders.top = above.flatMap { self.cell(column, $0).second }
        if borders.top == nil || borders.top == cell.first { borders.top = try edgePlane(.top, column, row) }
        let below = row < lastRow ? row + 1 : grid.wrapsHeight ? 0 : nil
        borders.bottom = below.flatMap { self.cell(column, $0).first }
        if borders.bottom == nil || borders.bottom == cell.second {
            borders.bottom = try edgePlane(.bottom, column, row)
        }
        let before = column > 0 ? column - 1 : grid.wrapsWidth ? lastColumn : nil
        borders.left = before.flatMap { self.cell($0, row).first }
        if borders.left == nil || borders.left == cell.second { borders.left = try edgePlane(.left, column, row) }
        let after = column < lastColumn ? column + 1 : grid.wrapsWidth ? 0 : nil
        borders.right = after.flatMap { self.cell($0, row).second }
        if borders.right == nil || borders.right == cell.first { borders.right = try edgePlane(.right, column, row) }
        return borders
    }

    /// Returns the plane through an edge of a cell at right angles to the cell (`CM_EdgePlaneNum`).
    ///
    /// - Parameters:
    ///   - edge: The edge.
    ///   - column: The cell's column.
    ///   - row: The cell's row.
    /// - Returns: The plane's index, or `nil` when the edge has no length or the cell no plane. id reads in front of
    ///   its planes in the second case, but the cell then has no facets.
    /// - Throws: `EngineError.drop(_:)` when the surface needs too many planes.
    private mutating func edgePlane(_ edge: Edge, _ column: Int, _ row: Int) throws(EngineError) -> Int? {
        let cell = cell(column, row)
        let corners = corners(column, row)
        // The triangle the edge belongs to, the point that the plane rises from, and the two points in order.
        let (plane, base, start, end) =
            switch edge {
            case .top: (cell.first ?? cell.second, corners[0], corners[0], corners[1])
            case .right: (cell.first ?? cell.second, corners[1], corners[1], corners[2])
            case .bottom: (cell.second ?? cell.first, corners[3], corners[2], corners[3])
            case .left: (cell.second ?? cell.first, corners[0], corners[3], corners[0])
            case .firstDiagonal: (cell.first ?? cell.second, corners[2], corners[2], corners[0])
            case .secondDiagonal: (cell.second ?? cell.first, corners[0], corners[0], corners[2])
            }
        guard let plane else { return nil }
        return try planes.index(through: start, end, base + planes.planes[plane].normal * 4)
    }

    /// Adds a facet, unless its borders don't enclose it.
    ///
    /// - Parameters:
    ///   - plane: The facet's plane, or `nil` when its points lie on one line.
    ///   - sides: The planes at its sides.
    ///   - corners: Its points.
    /// - Throws: `EngineError.drop(_:)` when the bevels need too many planes.
    private mutating func addFacet(on plane: Int?, sides: [Int?], corners: [Vector3]) throws(EngineError) {
        guard let plane, var facet = orientedBorders(sides, corners: corners),
            let winding = try winding(on: plane, inside: facet), Self.isReasonable(winding.bounds)
        else { return }
        try addBevels(to: &facet, on: plane, shape: winding)
        let start = borders.count
        borders += facet
        facets.append(PatchFacet(surfacePlane: plane, borders: start..<borders.count))
    }

    /// Finds which way each side's plane faces (`CM_SetBorderInward`).
    ///
    /// - Parameters:
    ///   - sides: The planes at a facet's sides.
    ///   - corners: The facet's points.
    /// - Returns: The borders, or `nil` when a side has no plane or all the points lie on it.
    private func orientedBorders(_ sides: [Int?], corners: [Vector3]) -> [PatchBorder]? {
        var borders: [PatchBorder] = []
        for side in sides {
            guard let side else { return nil }
            let places = corners.map { planes.side(of: side, from: $0) }
            let (hasFront, hasBack) = (places.contains(.front), places.contains(.back))
            guard hasFront || hasBack else { return nil }
            // With points on both sides id only warns developers, and takes the plane as facing out.
            borders.append(PatchBorder(planeIndex: side, isInward: hasFront && !hasBack))
        }
        return borders
    }

    /// Returns whether a facet has a size a map can have (the end of `CM_ValidateFacet`).
    ///
    /// - Parameter bounds: The box round the facet.
    /// - Returns: `false` when a border must be missing.
    private static func isReasonable(_ bounds: Bounds) -> Bool {
        (0..<3).allSatisfy { axis in
            !(bounds.maximum[axis] - bounds.minimum[axis] > Winding.maximumReach)
                && !(bounds.minimum[axis] >= Winding.maximumReach) && !(bounds.maximum[axis] <= -Winding.maximumReach)
        }
    }
}
