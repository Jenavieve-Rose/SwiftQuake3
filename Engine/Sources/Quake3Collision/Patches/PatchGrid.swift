// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A curved surface's points, made dense enough that flat pieces between them are close to the curve
/// (`cGrid_t`, `cm_patch.c`).
///
/// ``PatchFacetBuilder`` makes facets from it.
///
/// ```swift
/// let grid = try PatchGrid(width: 3, height: 3, points: controlPoints)
/// let cellCount = (grid.width - 1) * (grid.height - 1)
/// ```
struct PatchGrid {
    /// The largest number of points along a side (`MAX_GRID_SIZE`, `cm_patch.h`).
    static let maximumSide = 129

    /// How far the curve may be from the flat pieces, in world units (`SUBDIVIDE_DISTANCE`, `cm_patch.h`).
    static let subdivisionDistance: Float = 16

    /// The points in columns, each with ``height`` points.
    private(set) var columns: [[Vector3]]

    /// A Boolean value that indicates whether the first and last columns are the same points.
    private(set) var wrapsWidth = false

    /// A Boolean value that indicates whether the first and last rows are the same points.
    private(set) var wrapsHeight = false

    /// The number of columns, at least 1.
    var width: Int { columns.count }

    /// The number of rows, at least 1.
    var height: Int { columns.first?.count ?? 0 }

    /// Subdivides a patch (the first half of `CM_GeneratePatchCollide`).
    ///
    /// - Parameters:
    ///   - width: The number of control points in a row, odd and at least 3.
    ///   - height: The number of rows, odd and at least 3.
    ///   - points: The control points in rows.
    /// - Throws: `EngineError.drop(_:)` when the size isn't a patch's, or when the curve needs more than
    ///   ``maximumSide`` columns or rows. id writes outside its grid then.
    init(width: Int, height: Int, points: [Vector3]) throws(EngineError) {
        guard width > 2, height > 2, points.count == width * height else {
            throw .drop("CM_GeneratePatchFacets: bad parameters: (\(width), \(height), \(points.count))")
        }
        guard !width.isMultiple(of: 2), !height.isMultiple(of: 2) else {
            throw .drop("CM_GeneratePatchFacets: even sizes are invalid for quadratic meshes")
        }
        guard width <= Self.maximumSide, height <= Self.maximumSide else {
            throw .drop("CM_GeneratePatchFacets: source is > MAX_GRID_SIZE")
        }
        columns = (0..<width).map { column in (0..<height).map { row in points[row * width + column] } }
        try refineColumns()
        transpose()
        try refineColumns()
    }

    /// Checks whether the surface closes, then makes the columns as dense as the curve needs.
    ///
    /// - Throws: `EngineError.drop(_:)` when that takes too many.
    private mutating func refineColumns() throws(EngineError) {
        wrapsWidth = zip(columns[0], columns[width - 1]).allSatisfy {
            Self.areClose($0, $1, within: CollisionEpsilon.wrapPoint)
        }
        try subdivideColumns()
        removeRepeatedColumns()
    }

    /// Adds and removes columns until every point is on the curve and flat pieces are close enough to it
    /// (`CM_SubdivideGridColumns`).
    ///
    /// - Throws: `EngineError.drop(_:)` when that takes too many.
    private mutating func subdivideColumns() throws(EngineError) {
        var index = 0
        while index < width - 2 {
            // The middle column of three is off the curve. It only pulls the curve towards it.
            let (first, middle, last) = (columns[index], columns[index + 1], columns[index + 2])
            let isFlat = first.indices.allSatisfy { !Self.needsSubdivision(first[$0], middle[$0], last[$0]) }
            if isFlat {
                columns.remove(at: index + 1)
                index += 1
                continue
            }
            let left = zip(first, middle).map { 0.5 * ($0 + $1) }
            let right = zip(middle, last).map { 0.5 * ($0 + $1) }
            let centre = zip(left, right).map { 0.5 * ($0 + $1) }
            columns.replaceSubrange(index + 1...index + 1, with: [left, centre, right])
            // The new column beside the first is off the curve again, so the first stays where it is.
            guard width <= Self.maximumSide else {
                throw .drop("CM_GeneratePatchFacets: grid is > MAX_GRID_SIZE")
            }
        }
    }

    /// Returns whether a curve is too far from a straight line (`CM_NeedsSubdivision`).
    ///
    /// - Parameters:
    ///   - first: The curve's start.
    ///   - middle: The point that pulls it.
    ///   - last: The curve's end.
    /// - Returns: `true` when the curve's middle is at least ``subdivisionDistance`` from the line's.
    private static func needsSubdivision(_ first: Vector3, _ middle: Vector3, _ last: Vector3) -> Bool {
        let straight = 0.5 * (first + last)
        let curved = 0.5 * (0.5 * (first + middle) + 0.5 * (middle + last))
        return (curved - straight).length >= subdivisionDistance
    }

    /// Removes each column that has the same points as the one before it (`CM_RemoveDegenerateColumns`).
    private mutating func removeRepeatedColumns() {
        var index = 0
        while index < width - 1 {
            let isRepeated = zip(columns[index], columns[index + 1]).allSatisfy {
                Self.areClose($0, $1, within: CollisionEpsilon.samePoint)
            }
            if isRepeated { columns.remove(at: index + 1) } else { index += 1 }
        }
    }

    /// Returns whether two points count as one (`CM_ComparePoints`).
    ///
    /// - Parameters:
    ///   - first: A point.
    ///   - second: Another point.
    ///   - distance: How far apart they may be along each axis, in world units.
    /// - Returns: `true` when they are that close.
    private static func areClose(_ first: Vector3, _ second: Vector3, within distance: Double) -> Bool {
        let difference = first - second
        return (0..<3).allSatisfy { !(Double(abs(difference[$0])) > distance) }
    }

    /// Exchanges columns and rows (`CM_TransposeGrid`).
    private mutating func transpose() {
        columns = (0..<height).map { row in columns.map { $0[row] } }
        swap(&wrapsWidth, &wrapsHeight)
    }
}
