// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A curved surface of the map, subdivided into a grid of vertices (`srfGridMesh_t`, `tr_local.h`).
///
/// ``init(subdividing:width:height:subdivisions:)`` makes one from a patch's control points as `tr_curve.c` did;
/// the world's load then stitches grids of the same level-of-detail group together and shares their errors
/// (``WorldStitching``). Each frame, the grid is drawn with the columns and rows whose error is small enough for
/// the distance it is seen from (``GridTessellation``).
///
/// Vertices are stored row after row: the vertex of column `i` and row `j` is `vertices[j * width + i]`.
///
/// ```swift
/// let grid = PatchGrid(subdividing: points, width: 3, height: 3, subdivisions: 4)
/// print(grid.width, grid.height, grid.widthLodError)
/// ```
public struct PatchGrid: Equatable, Sendable {
    /// The most columns or rows a grid can have (`MAX_GRID_SIZE`).
    public static let maximumSide = 65

    /// The columns.
    public internal(set) var width: Int

    /// The rows.
    public internal(set) var height: Int

    /// The vertices, row after row.
    public internal(set) var vertices: [DrawVertex]

    /// For each column, the distance error that dropping it gives, as 1 / error, or 999 for a straight one;
    /// a column is drawn when this is at most the view's allowance (`widthLodError`).
    public internal(set) var widthLodError: [Float]

    /// For each row, the same as ``widthLodError`` (`heightLodError`).
    public internal(set) var heightLodError: [Float]

    /// The box round the vertices (`meshBounds`).
    public internal(set) var bounds: Bounds

    /// The box's centre (`localOrigin`).
    public internal(set) var localOrigin: Vector3

    /// The distance from the centre to the box's lowest corner (`meshRadius`).
    public internal(set) var meshRadius: Float

    /// The centre of the group of patches that must subdivide alike, from the map (`lodOrigin`).
    public internal(set) var lodOrigin: Vector3

    /// The group's radius (`lodRadius`).
    public internal(set) var lodRadius: Float

    /// A Boolean value that indicates whether stitching has gone through the grid (`lodStitched`).
    var isStitched = false

    /// Whether sharing errors has reached the grid: 0 not yet, 2 done (`lodFixed`).
    var lodFixed = 0

    /// Creates a grid from a full table of vertices, with its bounds and centre worked out
    /// (`R_CreateSurfaceGridMesh`).
    ///
    /// - Parameters:
    ///   - control: The table, ``maximumSide`` × ``maximumSide`` vertices, row after row.
    ///   - width: The columns used.
    ///   - height: The rows used.
    ///   - errors: The column errors, then the row errors, each with at least `width` or `height` values.
    init(control: [DrawVertex], width: Int, height: Int, errors: (width: [Float], height: [Float])) {
        self.width = width
        self.height = height
        var vertices: [DrawVertex] = []
        vertices.reserveCapacity(width * height)
        for row in 0..<height {
            for column in 0..<width { vertices.append(control[row * Self.maximumSide + column]) }
        }
        self.vertices = vertices
        widthLodError = Array(errors.width.prefix(width))
        heightLodError = Array(errors.height.prefix(height))
        bounds = Bounds(containing: vertices.map(\.position))
        localOrigin = (bounds.minimum + bounds.maximum) * 0.5
        meshRadius = (bounds.minimum - localOrigin).length
        lodOrigin = localOrigin
        lodRadius = meshRadius
    }

    /// Accesses the vertex at a column and row.
    ///
    /// - Parameters:
    ///   - column: The column.
    ///   - row: The row.
    subscript(column: Int, row: Int) -> DrawVertex { vertices[row * width + column] }
}
