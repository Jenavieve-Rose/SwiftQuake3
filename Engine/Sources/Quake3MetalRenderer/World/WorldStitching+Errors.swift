// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension WorldStitching {
    /// Gives every in-between edge vertex that grids of one group share the error of the first grid that has it,
    /// so that they drop it at the same distance (`R_FixSharedVertexLodError`, `tr_bsp.c`).
    ///
    /// - Parameter grids: The grids by surface number.
    static func shareErrors(_ grids: inout [PatchGrid?]) {
        for index in grids.indices {
            guard var grid = grids[index], grid.lodFixed == 0 else { continue }
            grid.lodFixed = 2
            grids[index] = grid
            shareErrors(of: index, from: index + 1, in: &grids)
        }
    }

    /// Copies one grid's edge errors to the grids of its group from `start` on that share its edge vertices,
    /// then does the same from each grid it changed (`R_FixSharedVertexLodError_r`).
    ///
    /// - Parameters:
    ///   - source: The grid whose errors are copied.
    ///   - start: The first surface number looked at.
    ///   - grids: The grids by surface number.
    private static func shareErrors(of source: Int, from start: Int, in grids: inout [PatchGrid?]) {
        guard let first = grids[source] else { return }
        for index in start..<max(grids.count, start) {
            guard var second = grids[index], second.lodFixed != 2, isSameGroup(first, second) else { continue }
            var isTouched = false
            for n in 0..<2 {
                let offset = n == 1 ? (first.height - 1) * first.width : 0
                if hasMergedPoints(inRowOf: first, offset: offset) { continue }
                for k in stride(from: 1, to: first.width - 1, by: 1) {
                    let point = first.vertices[k + offset].position
                    isTouched = copy(first.widthLodError[k], at: point, into: &second) || isTouched
                }
            }
            for n in 0..<2 {
                let offset = n == 1 ? first.width - 1 : 0
                if hasMergedPoints(inColumnOf: first, offset: offset) { continue }
                for k in stride(from: 1, to: first.height - 1, by: 1) {
                    let point = first.vertices[first.width * k + offset].position
                    isTouched = copy(first.heightLodError[k], at: point, into: &second) || isTouched
                }
            }
            guard isTouched else { continue }
            second.lodFixed = 2
            grids[index] = second
            shareErrors(of: index, from: start, in: &grids)
        }
    }

    /// Gives the second grid's in-between edge vertices at a point an error, and returns whether any was there.
    ///
    /// - Parameters:
    ///   - error: The first grid's error for its vertex.
    ///   - point: The vertex.
    ///   - grid: The second grid.
    /// - Returns: `true` when the second grid has the vertex on one of its edges.
    private static func copy(_ error: Float, at point: Vector3, into grid: inout PatchGrid) -> Bool {
        var isTouched = false
        for m in 0..<2 {
            let offset = m == 1 ? (grid.height - 1) * grid.width : 0
            if hasMergedPoints(inRowOf: grid, offset: offset) { continue }
            for l in stride(from: 1, to: grid.width - 1, by: 1)
            where isSame(point, grid.vertices[l + offset].position) {
                grid.widthLodError[l] = error
                isTouched = true
            }
        }
        for m in 0..<2 {
            let offset = m == 1 ? grid.width - 1 : 0
            if hasMergedPoints(inColumnOf: grid, offset: offset) { continue }
            for l in stride(from: 1, to: grid.height - 1, by: 1)
            where isSame(point, grid.vertices[grid.width * l + offset].position) {
                grid.heightLodError[l] = error
                isTouched = true
            }
        }
        return isTouched
    }
}
