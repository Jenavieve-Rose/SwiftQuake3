// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension PatchGrid {
    /// The eight directions to a vertex's neighbours, as column and row steps, in id's order.
    private static let neighbours: [(column: Int, row: Int)] = [
        (0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0), (-1, 1),
    ]

    /// Works out every vertex's normal from its neighbours, wrapping round a grid that closes on itself
    /// (`MakeMeshNormals`, `tr_curve.c`).
    ///
    /// For each of the eight directions the nearest neighbour up to three steps away that isn't on top of the
    /// vertex is taken; the normals of the triangles between consecutive ones are summed and made unit length.
    ///
    /// - Parameters:
    ///   - control: The table.
    ///   - width: The columns in use.
    ///   - height: The rows in use.
    static func makeNormals(in control: inout ControlTable, width: Int, height: Int) {
        let wrapsWidth = (0..<height).allSatisfy { row in
            let delta = control[row, 0].position - control[row, width - 1].position
            return !(delta.dot(delta) > 1)
        }
        let wrapsHeight = (0..<width).allSatisfy { column in
            let delta = control[0, column].position - control[height - 1, column].position
            return !(delta.dot(delta) > 1)
        }
        for i in 0..<width {
            for j in 0..<height {
                let base = control[j, i].position
                var around = [Vector3](repeating: .zero, count: 8)
                var isGood = [Bool](repeating: false, count: 8)
                for k in 0..<8 {
                    for distance in 1...3 {
                        var x = i + neighbours[k].column * distance
                        var y = j + neighbours[k].row * distance
                        if wrapsWidth {
                            if x < 0 { x = width - 1 + x } else if x >= width { x = 1 + x - width }
                        }
                        if wrapsHeight {
                            if y < 0 { y = height - 1 + y } else if y >= height { y = 1 + y - height }
                        }
                        // The patch's edge.
                        guard x >= 0, x < width, y >= 0, y < height else { break }
                        let (direction, length) = (control[y, x].position - base).normalizedWithLength()
                        // On top of the vertex: one step further.
                        guard length != 0 else { continue }
                        isGood[k] = true
                        around[k] = direction
                        break
                    }
                }
                var sum = Vector3.zero
                for k in 0..<8 where isGood[k] && isGood[(k + 1) & 7] {
                    let (normal, length) = around[(k + 1) & 7].cross(around[k]).normalizedWithLength()
                    if length == 0 { continue }
                    sum = normal + sum
                }
                control[j, i].normal = sum.normalizedWithLength().direction
            }
        }
    }

    /// Returns the grid with a column added after `column - 1`, halfway between its neighbours except at one
    /// row, which takes a point given (`R_GridInsertColumn`, `tr_curve.c`).
    ///
    /// Stitching adds the column so that the grid meets a neighbour that has a vertex there. The group's
    /// level-of-detail centre and radius are kept.
    ///
    /// - Parameters:
    ///   - column: Where the new column goes, at least 1.
    ///   - row: The row whose vertex is moved to `point`.
    ///   - point: The neighbour's vertex.
    ///   - error: The new column's error.
    /// - Returns: The new grid, or `nil` when it would have more than ``maximumSide`` columns.
    func insertingColumn(at column: Int, row: Int, point: Vector3, error: Float) -> PatchGrid? {
        let newWidth = width + 1
        guard newWidth <= Self.maximumSide else { return nil }
        var control = ControlTable()
        var errors = [[Float]](repeating: [Float](repeating: 0, count: Self.maximumSide), count: 2)
        var old = 0
        for i in 0..<newWidth {
            if i == column {
                for j in 0..<height {
                    control[j, i] = .midpoint(of: self[i - 1, j], and: self[i, j])
                    if j == row { control[j, i].position = point }
                }
                errors[0][i] = error
                continue
            }
            errors[0][i] = widthLodError[old]
            for j in 0..<height { control[j, i] = self[old, j] }
            old += 1
        }
        for j in 0..<height { errors[1][j] = heightLodError[j] }
        Self.makeNormals(in: &control, width: newWidth, height: height)
        var grid = PatchGrid(control: control.cells, width: newWidth, height: height, errors: (errors[0], errors[1]))
        grid.lodRadius = lodRadius
        grid.lodOrigin = lodOrigin
        return grid
    }

    /// Returns the grid with a row added after `row - 1`, halfway between its neighbours except at one column,
    /// which takes a point given (`R_GridInsertRow`, `tr_curve.c`).
    ///
    /// - Parameters:
    ///   - row: Where the new row goes, at least 1.
    ///   - column: The column whose vertex is moved to `point`.
    ///   - point: The neighbour's vertex.
    ///   - error: The new row's error.
    /// - Returns: The new grid, or `nil` when it would have more than ``maximumSide`` rows.
    func insertingRow(at row: Int, column: Int, point: Vector3, error: Float) -> PatchGrid? {
        let newHeight = height + 1
        guard newHeight <= Self.maximumSide else { return nil }
        var control = ControlTable()
        var errors = [[Float]](repeating: [Float](repeating: 0, count: Self.maximumSide), count: 2)
        var old = 0
        for i in 0..<newHeight {
            if i == row {
                for j in 0..<width {
                    control[i, j] = .midpoint(of: self[j, i - 1], and: self[j, i])
                    if j == column { control[i, j].position = point }
                }
                errors[1][i] = error
                continue
            }
            errors[1][i] = heightLodError[old]
            for j in 0..<width { control[i, j] = self[j, old] }
            old += 1
        }
        for j in 0..<width { errors[0][j] = widthLodError[j] }
        Self.makeNormals(in: &control, width: width, height: newHeight)
        var grid = PatchGrid(control: control.cells, width: width, height: newHeight, errors: (errors[0], errors[1]))
        grid.lodRadius = lodRadius
        grid.lodOrigin = lodOrigin
        return grid
    }
}
