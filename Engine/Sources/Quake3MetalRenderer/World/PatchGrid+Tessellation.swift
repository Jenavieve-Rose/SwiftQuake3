// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A run of a patch's triangles that fits in one batch of the back end.
///
/// A batch is id's `shaderCommands_t`, whose arrays hold so many points and indexes.
/// ``PatchGrid/tessellated(lodError:capacity:)`` cuts a patch into chunks when it has more points or indexes
/// than a batch holds, as `RB_SurfaceGrid` does by drawing what it has and starting again.
public struct PatchChunk: Equatable, Sendable {
    /// The chunk's points: rows of the grid's columns that the level of detail keeps.
    public var vertices: [DrawVertex]

    /// Three indexes into ``vertices`` for each triangle, two triangles to a cell.
    public var indexes: [Int32]
}

extension PatchGrid {
    /// The most points and indexes one batch holds (`SHADER_MAX_VERTEXES` and `SHADER_MAX_INDEXES`).
    public static let batchCapacity = SIMD2(1000, 6000)

    /// Returns the largest error a row or column may have and still be left out, for a viewer
    /// (`LodErrorForVolume`, `tr_surface.c`).
    ///
    /// The nearer the patch's bounding sphere is along the view's forward axis, the smaller the error allowed.
    ///
    /// ```swift
    /// let error = grid.lodError(orientation: .world(viewOrigin: eye), viewOrigin: eye, viewForward: forward,
    ///                           curveError: 250)
    /// ```
    ///
    /// - Parameters:
    ///   - orientation: The space the patch is in: the world's, or a brush model's.
    ///   - viewOrigin: The viewer's origin.
    ///   - viewForward: The viewer's forward axis.
    ///   - curveError: `r_lodCurveError`; a negative value allows no error.
    /// - Returns: The allowed error.
    public func lodError(orientation: Orientation, viewOrigin: Vector3, viewForward: Vector3, curveError: Float)
        -> Float
    {
        if curveError < 0 { return 0 }
        let offset = orientation.worldPoint(lodOrigin) - viewOrigin
        var distance = abs(offset.dot(viewForward)) - lodRadius
        if distance < 1 { distance = 1 }
        return curveError / distance
    }

    /// Returns the patch's points and triangles at a level of detail, in batches (`RB_SurfaceGrid`).
    ///
    /// The first and last rows and columns always stay; an inner one stays when its error is no more than
    /// `lodError`. The rows are cut into chunks that fit `capacity`, each chunk repeating the last row of the
    /// one before.
    ///
    /// ```swift
    /// for chunk in grid.tessellated(lodError: error) { draw(chunk.vertices, chunk.indexes) }
    /// ```
    ///
    /// - Parameters:
    ///   - lodError: The largest error a row or column may have and still be left out.
    ///   - capacity: The most points and indexes in a chunk.
    /// - Returns: The chunks, in order.
    public func tessellated(lodError: Float, capacity: SIMD2<Int> = batchCapacity) -> [PatchChunk] {
        let columns = [0] + (1..<max(width - 1, 1)).filter { widthLodError[$0] <= lodError } + [width - 1]
        let rows = [0] + (1..<max(height - 1, 1)).filter { heightLodError[$0] <= lodError } + [height - 1]
        var chunks: [PatchChunk] = []
        var current = PatchChunk(vertices: [], indexes: [])
        var used = 0
        while used < rows.count - 1 {
            var vertexRows = 0
            var indexRows = 0
            while true {
                vertexRows = (capacity.x - current.vertices.count) / columns.count
                indexRows = (capacity.y - current.indexes.count) / (columns.count * 6)
                guard vertexRows < 2 || indexRows < 1 else { break }
                if !current.indexes.isEmpty { chunks.append(current) }
                current = PatchChunk(vertices: [], indexes: [])
            }
            var count = indexRows
            if vertexRows < indexRows + 1 { count = vertexRows - 1 }
            if used + count > rows.count { count = rows.count - used }
            let first = Int32(current.vertices.count)
            for row in rows[used..<used + count] {
                for column in columns { current.vertices.append(vertices[row * width + column]) }
            }
            let stride = Int32(columns.count)
            for row in 0..<Int32(count - 1) {
                for column in 0..<stride - 1 {
                    let second = first + row * stride + column + 1
                    let corner = second - 1
                    let below = corner + stride
                    current.indexes += [corner, below, second, second, below, below + 1]
                }
            }
            used += count - 1
        }
        if !current.indexes.isEmpty { chunks.append(current) }
        return chunks
    }
}
