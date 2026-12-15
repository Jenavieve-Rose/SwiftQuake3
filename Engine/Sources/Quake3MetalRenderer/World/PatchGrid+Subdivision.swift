// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A table of ``PatchGrid/maximumSide`` × ``PatchGrid/maximumSide`` vertices, as `tr_curve.c` worked in
/// (`drawVert_t ctrl[MAX_GRID_SIZE][MAX_GRID_SIZE]`).
///
/// It is indexed `[row, column]`. Transposing leaves stale values outside the part in use, as id's did; nothing
/// reads them.
struct ControlTable {
    /// The vertices, row after row of ``PatchGrid/maximumSide``.
    var cells = [DrawVertex](repeating: .zero, count: PatchGrid.maximumSide * PatchGrid.maximumSide)

    /// Accesses the vertex at a row and column.
    ///
    /// - Parameters:
    ///   - row: The row.
    ///   - column: The column.
    subscript(row: Int, column: Int) -> DrawVertex {
        get { cells[row * PatchGrid.maximumSide + column] }
        set { cells[row * PatchGrid.maximumSide + column] = newValue }
    }

    /// Swaps rows and columns of the part in use (`Transpose`).
    ///
    /// - Parameters:
    ///   - width: The columns in use.
    ///   - height: The rows in use.
    mutating func transpose(width: Int, height: Int) {
        if width > height {
            for i in 0..<height {
                for j in (i + 1)..<max(width, i + 1) {
                    if j < height {
                        let swapped = self[j, i]
                        self[j, i] = self[i, j]
                        self[i, j] = swapped
                    } else {
                        self[j, i] = self[i, j]
                    }
                }
            }
        } else {
            for i in 0..<width {
                for j in (i + 1)..<max(height, i + 1) {
                    if j < width {
                        let swapped = self[i, j]
                        self[i, j] = self[j, i]
                        self[j, i] = swapped
                    } else {
                        self[i, j] = self[j, i]
                    }
                }
            }
        }
    }

    /// Reverses the order of each row's columns (`InvertCtrl`).
    ///
    /// - Parameters:
    ///   - width: The columns in use.
    ///   - height: The rows in use.
    mutating func reverseColumns(width: Int, height: Int) {
        for i in 0..<height {
            for j in 0..<(width / 2) {
                let swapped = self[i, j]
                self[i, j] = self[i, width - 1 - j]
                self[i, width - 1 - j] = swapped
            }
        }
    }

    /// Moves every in-between vertex onto the curve its neighbours approximate (`PutPointsOnCurve`).
    ///
    /// - Parameters:
    ///   - width: The columns in use.
    ///   - height: The rows in use.
    mutating func putPointsOnCurve(width: Int, height: Int) {
        for i in 0..<width {
            for j in stride(from: 1, to: height, by: 2) {
                let previous = DrawVertex.midpoint(of: self[j, i], and: self[j + 1, i])
                let next = DrawVertex.midpoint(of: self[j, i], and: self[j - 1, i])
                self[j, i] = .midpoint(of: previous, and: next)
            }
        }
        for j in 0..<height {
            for i in stride(from: 1, to: width, by: 2) {
                let previous = DrawVertex.midpoint(of: self[j, i], and: self[j, i + 1])
                let next = DrawVertex.midpoint(of: self[j, i], and: self[j, i - 1])
                self[j, i] = .midpoint(of: previous, and: next)
            }
        }
    }
}

extension PatchGrid {
    /// Creates a grid from a patch's control points, subdivided until no curve strays further than
    /// `subdivisions` from its straight lines (`R_SubdividePatchToGrid`, `tr_curve.c`).
    ///
    /// Each pair of spans is split in two while its midpoint strays more than `subdivisions` units, then the
    /// in-between points are put on the curve, straight columns and rows are removed, the grid is turned so
    /// that it is wider than high, and normals are worked out.
    ///
    /// ```swift
    /// let grid = PatchGrid(subdividing: points, width: 3, height: 3, subdivisions: 4)
    /// ```
    ///
    /// - Parameters:
    ///   - points: The control points, row after row; `width × height` of them.
    ///   - width: The control points in a row, odd and at most 31.
    ///   - height: The rows, odd and at most 31.
    ///   - subdivisions: The largest distance allowed between curve and lines (`r_subdivisions`).
    public init(subdividing points: [DrawVertex], width: Int, height: Int, subdivisions: Float) {
        var control = ControlTable()
        var width = width
        var height = height
        for i in 0..<width {
            for j in 0..<height { control[j, i] = points[j * width + i] }
        }
        var errors = [[Float]](repeating: [Float](repeating: 0, count: Self.maximumSide), count: 2)
        for direction in 0..<2 {
            var j = 0
            while j + 2 < width {
                // The farthest the curve's midpoints are from the lines between control points.
                var maximum: Float = 0
                for i in 0..<height {
                    let start = control[i, j].position
                    let peak = (start + control[i, j + 1].position * 2 + control[i, j + 2].position) * 0.25
                    let offset = peak - start
                    var along = control[i, j + 2].position - start
                    along.normalize()
                    let away = offset - along * offset.dot(along)
                    let length = away.dot(away)
                    if length > maximum { maximum = length }
                }
                maximum = maximum.squareRoot()
                if maximum < 0.1 {
                    // Every point is on its line: the columns go.
                    errors[direction][j + 1] = 999
                } else if width + 2 > Self.maximumSide || maximum <= subdivisions {
                    errors[direction][j + 1] = 1 / maximum
                } else {
                    errors[direction][j + 2] = 1 / maximum
                    width += 2
                    for i in 0..<height {
                        let previous = DrawVertex.midpoint(of: control[i, j], and: control[i, j + 1])
                        let next = DrawVertex.midpoint(of: control[i, j + 1], and: control[i, j + 2])
                        let middle = DrawVertex.midpoint(of: previous, and: next)
                        var k = width - 1
                        while k > j + 3 {
                            control[i, k] = control[i, k - 2]
                            k -= 1
                        }
                        control[i, j + 1] = previous
                        control[i, j + 2] = middle
                        control[i, j + 3] = next
                    }
                    // The new spans may need more.
                    j -= 2
                }
                j += 2
            }
            control.transpose(width: width, height: height)
            swap(&width, &height)
        }
        control.putPointsOnCurve(width: width, height: height)
        Self.removeStraightLines(from: &control, errors: &errors, width: &width, height: &height)
        // Longer strips: the grid is turned to be wider than high.
        if height > width {
            control.transpose(width: width, height: height)
            let copy = errors
            for i in 0..<width { errors[1][i] = copy[0][i] }
            for i in 0..<height { errors[0][i] = copy[1][height - 1 - i] }
            swap(&width, &height)
            control.reverseColumns(width: width, height: height)
        }
        Self.makeNormals(in: &control, width: width, height: height)
        self.init(control: control.cells, width: width, height: height, errors: (errors[0], errors[1]))
    }

    /// Removes the in-between columns and rows marked straight (999), shifting the rest and their errors.
    ///
    /// - Parameters:
    ///   - control: The table.
    ///   - errors: The column errors, then the row errors.
    ///   - width: The columns in use, made fewer.
    ///   - height: The rows in use, made fewer.
    private static func removeStraightLines(
        from control: inout ControlTable, errors: inout [[Float]], width: inout Int, height: inout Int
    ) {
        var i = 1
        while i < width - 1 {
            if errors[0][i] == 999 {
                for j in (i + 1)..<width {
                    for k in 0..<height { control[k, j - 1] = control[k, j] }
                    errors[0][j - 1] = errors[0][j]
                }
                width -= 1
            }
            i += 1
        }
        i = 1
        while i < height - 1 {
            if errors[1][i] == 999 {
                for j in (i + 1)..<height {
                    for k in 0..<width { control[j - 1, k] = control[j, k] }
                    errors[1][j - 1] = errors[1][j]
                }
                height -= 1
            }
            i += 1
        }
    }
}
