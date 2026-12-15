// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The world load's work on its grids: closing the cracks between patches of one level-of-detail group, then
/// giving vertices they share the same error (`R_StitchAllPatches`, `R_FixSharedVertexLodError`, `tr_bsp.c`).
///
/// Grids are kept by surface number; a surface that isn't a grid is `nil`. Points count as the same when no
/// coordinate differs by more than 0.1, as in id's.
///
/// ```swift
/// var grids: [PatchGrid?] = surfaces.map(\.grid)
/// let stitches = WorldStitching.stitchAll(&grids)
/// WorldStitching.shareErrors(&grids)
/// ```
enum WorldStitching {
    /// One step along an edge of the first grid: two vertices two apart, the one between them, and its error.
    private struct EdgeSpan {
        /// The first vertex.
        let start: Vector3

        /// The vertex two along.
        let end: Vector3

        /// The vertex between them, which the second grid takes.
        let middle: Vector3

        /// The error the new column or row gets.
        let error: Float
    }

    /// Returns `true` if two points are within 0.1 on every axis; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - first: One point.
    ///   - second: The other.
    /// - Returns: Whether they are the same point to the loader.
    static func isSame(_ first: Vector3, _ second: Vector3) -> Bool {
        (0..<3).allSatisfy { !(Double(abs(first[$0] - second[$0])) > 0.1) }
    }

    /// Returns `true` if two points are within 0.01 on every axis; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - first: One point.
    ///   - second: The other.
    /// - Returns: Whether they are on top of each other.
    private static func isOnTop(_ first: Vector3, _ second: Vector3) -> Bool {
        (0..<3).allSatisfy { Double(abs(first[$0] - second[$0])) < 0.01 }
    }

    /// Returns `true` if two grids are in the same level-of-detail group; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - first: One grid.
    ///   - second: The other.
    /// - Returns: Whether they share a group.
    static func isSameGroup(_ first: PatchGrid, _ second: PatchGrid) -> Bool {
        first.lodRadius == second.lodRadius && first.lodOrigin.x == second.lodOrigin.x
            && first.lodOrigin.y == second.lodOrigin.y && first.lodOrigin.z == second.lodOrigin.z
    }

    /// Returns `true` if two in-between vertices of a row are on top of each other (`R_MergedWidthPoints`).
    ///
    /// - Parameters:
    ///   - grid: The grid.
    ///   - offset: The row's first vertex.
    /// - Returns: Whether two of the row's in-between vertices coincide.
    static func hasMergedPoints(inRowOf grid: PatchGrid, offset: Int) -> Bool {
        for i in stride(from: 1, to: grid.width - 1, by: 1) {
            for j in stride(from: i + 1, to: grid.width - 1, by: 1)
            where isSame(grid.vertices[i + offset].position, grid.vertices[j + offset].position) {
                return true
            }
        }
        return false
    }

    /// Returns `true` if two in-between vertices of a column are on top of each other (`R_MergedHeightPoints`).
    ///
    /// - Parameters:
    ///   - grid: The grid.
    ///   - offset: The column.
    /// - Returns: Whether two of the column's in-between vertices coincide.
    static func hasMergedPoints(inColumnOf grid: PatchGrid, offset: Int) -> Bool {
        for i in stride(from: 1, to: grid.height - 1, by: 1) {
            for j in stride(from: i + 1, to: grid.height - 1, by: 1)
            where isSame(
                grid.vertices[grid.width * i + offset].position, grid.vertices[grid.width * j + offset].position)
            {
                return true
            }
        }
        return false
    }

    /// Stitches every grid to the others of its group until no crack of one missing vertex is left, and returns
    /// how many were closed (`R_StitchAllPatches`).
    ///
    /// - Parameter grids: The grids by surface number.
    /// - Returns: The number of columns and rows added.
    static func stitchAll(_ grids: inout [PatchGrid?]) -> Int {
        var count = 0
        var stitched = true
        while stitched {
            stitched = false
            for index in grids.indices {
                guard var grid = grids[index], !grid.isStitched else { continue }
                grid.isStitched = true
                grids[index] = grid
                stitched = true
                // R_TryStitchingPatch.
                for other in grids.indices {
                    guard let second = grids[other], let first = grids[index], isSameGroup(first, second) else {
                        continue
                    }
                    while stitch(index, to: other, in: &grids) { count += 1 }
                }
            }
        }
        return count
    }

    /// Returns the spans along the first grid's four edges, in the order id tries them.
    ///
    /// Spans that run backwards take their error from one place further on, as id's did; past the end that is
    /// 0, where id read whatever followed its table (DIFFERENCES.md).
    ///
    /// - Parameter grid: The first grid.
    /// - Returns: The spans of each edge whose in-between vertices aren't merged.
    private static func spans(of grid: PatchGrid) -> [EdgeSpan] {
        let width = grid.width
        let height = grid.height
        func point(_ index: Int) -> Vector3 { grid.vertices[index].position }
        func widthError(_ index: Int) -> Float { index < width ? grid.widthLodError[index] : 0 }
        func heightError(_ index: Int) -> Float { index < height ? grid.heightLodError[index] : 0 }
        var spans: [EdgeSpan] = []
        for n in 0..<2 {
            let offset = n == 1 ? (height - 1) * width : 0
            if hasMergedPoints(inRowOf: grid, offset: offset) { continue }
            for k in stride(from: 0, to: width - 2, by: 2) {
                spans.append(
                    EdgeSpan(
                        start: point(k + offset), end: point(k + 2 + offset), middle: point(k + 1 + offset),
                        error: grid.widthLodError[k + 1]))
            }
        }
        for n in 0..<2 {
            let offset = n == 1 ? width - 1 : 0
            if hasMergedPoints(inColumnOf: grid, offset: offset) { continue }
            for k in stride(from: 0, to: height - 2, by: 2) {
                spans.append(
                    EdgeSpan(
                        start: point(width * k + offset), end: point(width * (k + 2) + offset),
                        middle: point(width * (k + 1) + offset), error: grid.heightLodError[k + 1]))
            }
        }
        for n in 0..<2 {
            let offset = n == 1 ? (height - 1) * width : 0
            if hasMergedPoints(inRowOf: grid, offset: offset) { continue }
            for k in stride(from: width - 1, to: 1, by: -2) {
                spans.append(
                    EdgeSpan(
                        start: point(k + offset), end: point(k - 2 + offset), middle: point(k - 1 + offset),
                        error: widthError(k + 1)))
            }
        }
        for n in 0..<2 {
            let offset = n == 1 ? width - 1 : 0
            if hasMergedPoints(inColumnOf: grid, offset: offset) { continue }
            for k in stride(from: height - 1, to: 1, by: -2) {
                spans.append(
                    EdgeSpan(
                        start: point(width * k + offset), end: point(width * (k - 2) + offset),
                        middle: point(width * (k - 1) + offset), error: heightError(k + 1)))
            }
        }
        return spans
    }

    /// Adds one column or row to the second grid where it misses a vertex the first has on a shared edge, and
    /// returns whether it did (`R_StitchPatches`).
    ///
    /// - Parameters:
    ///   - first: The first grid's surface number.
    ///   - second: The second grid's, which may be the same.
    ///   - grids: The grids by surface number.
    /// - Returns: `true` when a column or row was added.
    static func stitch(_ first: Int, to second: Int, in grids: inout [PatchGrid?]) -> Bool {
        guard let one = grids[first], let other = grids[second] else { return false }
        for span in spans(of: one) {
            if let grid = insertAcrossRows(span, into: other) ?? insertAcrossColumns(span, into: other) {
                var changed = grid
                changed.isStitched = false
                grids[second] = changed
                return true
            }
        }
        return false
    }

    /// Returns the grid with a column added where its top or bottom row spans the edge without the middle
    /// vertex, or `nil` when neither does.
    ///
    /// - Parameters:
    ///   - span: The first grid's span.
    ///   - grid: The second grid.
    /// - Returns: The grid with the column added, or `nil`.
    private static func insertAcrossRows(_ span: EdgeSpan, into grid: PatchGrid) -> PatchGrid? {
        for m in 0..<2 {
            if grid.width >= PatchGrid.maximumSide { break }
            let offset = m == 1 ? (grid.height - 1) * grid.width : 0
            for l in 0..<(grid.width - 1) {
                let here = grid.vertices[l + offset].position
                let next = grid.vertices[l + 1 + offset].position
                guard isSame(span.start, here), isSame(span.end, next), !isOnTop(here, next) else { continue }
                return grid.insertingColumn(
                    at: l + 1, row: m == 1 ? grid.height - 1 : 0, point: span.middle, error: span.error)
            }
        }
        return nil
    }

    /// Returns the grid with a row added where its left or right column spans the edge without the middle
    /// vertex, or `nil` when neither does.
    ///
    /// - Parameters:
    ///   - span: The first grid's span.
    ///   - grid: The second grid.
    /// - Returns: The grid with the row added, or `nil`.
    private static func insertAcrossColumns(_ span: EdgeSpan, into grid: PatchGrid) -> PatchGrid? {
        for m in 0..<2 {
            if grid.height >= PatchGrid.maximumSide { break }
            let offset = m == 1 ? grid.width - 1 : 0
            for l in 0..<(grid.height - 1) {
                let here = grid.vertices[grid.width * l + offset].position
                let next = grid.vertices[grid.width * (l + 1) + offset].position
                guard isSame(span.start, here), isSame(span.end, next), !isOnTop(here, next) else { continue }
                return grid.insertingRow(
                    at: l + 1, column: m == 1 ? grid.width - 1 : 0, point: span.middle, error: span.error)
            }
        }
        return nil
    }
}
