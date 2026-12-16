// SPDX-License-Identifier: GPL-2.0-or-later
// The brush hulls follow id Software's Quake III Arena 1.32b q3map (`BaseWindingForPlane`, `ChopWindingInPlace`,
// `polylib.c`); the brushes' bounds are `CM_BoundBrush` (`cm_load.c`).
public import Quake3Assets
public import Quake3Foundation
import simd

/// The world's solid brushes as closed triangle meshes, the walls that block sound (design doc 12.7).
///
/// A brush is the space behind all of its side planes. Each side's face is a huge square on its plane cut down by
/// every other side, as q3map made faces; the faces' corners are then joined where they meet, so each brush gives a
/// closed mesh whose every edge belongs to exactly two triangles. Only the world's own brushes count (the first
/// model's), and only solid ones: water, fog, triggers, clips and the brushes of doors and platforms give none.
///
/// ```swift
/// let geometry = OccluderGeometry(file: try BSPFile(contents: bytes, file: "maps/q3dm1.bsp"))
/// geometry.meshes.count  // one for each solid world brush
/// ```
public struct OccluderGeometry: Equatable, Sendable {
    /// One brush's closed mesh, in Quake units.
    public struct Mesh: Equatable, Sendable {
        /// The brush's number in the map.
        public var brush: Int

        /// The corners.
        public var positions: [Vector3] = []

        /// Three indices into ``positions`` for each triangle, clockwise seen from outside, as Quake winds faces.
        public var triangles: [UInt32] = []

        /// The smallest box around the corners.
        public var bounds: Bounds {
            positions.dropFirst().reduce(Bounds(minimum: positions.first ?? .zero, maximum: positions.first ?? .zero)) {
                Bounds(minimum: simd_min($0.minimum, $1), maximum: simd_max($0.maximum, $1))
            }
        }

        /// A Boolean value that indicates whether every edge belongs to exactly two triangles, once each way, so
        /// the mesh encloses a space.
        ///
        /// - Complexity: O(*n*), where *n* is the number of triangles.
        public var isClosed: Bool {
            guard !triangles.isEmpty else { return false }
            var edges: [UInt64: Int] = [:]
            for start in stride(from: 0, to: triangles.count, by: 3) {
                for corner in 0..<3 {
                    let from = UInt64(triangles[start + corner])
                    let to = UInt64(triangles[start + (corner + 1) % 3])
                    edges[from << 32 | to, default: 0] += 1
                }
            }
            return edges.allSatisfy { edge, count in
                count == 1 && edges[(edge & 0xffff_ffff) << 32 | edge >> 32] == 1
            }
        }
    }

    /// The meshes, one for each solid world brush, in the map's order.
    public var meshes: [Mesh] = []

    /// The size of the square each face starts as, larger than any map (`MAX_WORLD_COORD`).
    static let worldSize = 65_536.0

    /// How close two corners or a corner and a plane must be to count as one, in units (q3map's `ON_EPSILON`).
    static let epsilon = 0.1

    /// Creates the meshes of a map's solid world brushes.
    ///
    /// - Parameter file: The map.
    public init(file: BSPFile) {
        let world = file.models.first?.brushes ?? 0..<0
        let planes = file.planes
        for index in world where file.brushes.indices.contains(index) {
            let brush = file.brushes[index]
            guard file.materials.indices.contains(brush.materialIndex),
                file.materials[brush.materialIndex].contents.contains(.solid)
            else { continue }
            let sides = brush.sides.compactMap { side in
                file.brushSides.indices.contains(side) && planes.indices.contains(file.brushSides[side].planeIndex)
                    ? planes[file.brushSides[side].planeIndex] : nil
            }
            if let mesh = Self.mesh(of: sides, brush: index) { meshes.append(mesh) }
        }
    }

    /// Creates meshes from brushes given as their side planes, for tests and other sources of brushes.
    ///
    /// - Parameter brushes: Each brush's side planes, facing out.
    public init(brushes: [[Plane]]) {
        meshes = brushes.enumerated().compactMap { index, sides in Self.mesh(of: sides, brush: index) }
    }

    /// Returns the closed mesh of the space behind every plane, or `nil` when that space is empty or flat.
    ///
    /// - Parameters:
    ///   - sides: The brush's side planes, facing out.
    ///   - brush: The brush's number.
    /// - Returns: The mesh.
    static func mesh(of sides: [Plane], brush: Int) -> Mesh? {
        let planes = sides.map { (normal: SIMD3<Double>($0.normal), distance: Double($0.distance)) }
        var mesh = Mesh(brush: brush)
        var corners: [SIMD3<Double>] = []
        for (index, plane) in planes.enumerated() {
            var face = baseWinding(normal: plane.normal, distance: plane.distance)
            for (other, cut) in planes.enumerated() where other != index {
                // Two sides on the same plane: keep the first's face only, as q3map did.
                if simd_distance(cut.normal, plane.normal) < 1e-6, abs(cut.distance - plane.distance) < 1e-6 {
                    if other < index { face = [] }
                    continue
                }
                face = clip(face, normal: cut.normal, distance: cut.distance)
                if face.count < 3 { break }
            }
            let indices = face.map { point in corner(point, in: &corners) }
            let distinct = indices.enumerated().filter { $0.element != indices[($0.offset + 1) % indices.count] }
            let polygon = distinct.map(\.element)
            guard polygon.count >= 3 else { continue }
            for step in 1..<(polygon.count - 1) {
                mesh.triangles += [polygon[0], polygon[step], polygon[step + 1]].map(UInt32.init)
            }
        }
        guard !mesh.triangles.isEmpty else { return nil }
        mesh.positions = corners.map { Vector3(Float($0.x), Float($0.y), Float($0.z)) }
        return mesh
    }

    /// Returns the index of a corner, adding it when no corner lies within ``epsilon``.
    ///
    /// - Parameters:
    ///   - point: The corner.
    ///   - corners: The corners so far.
    /// - Returns: Its index.
    static func corner(_ point: SIMD3<Double>, in corners: inout [SIMD3<Double>]) -> Int {
        if let found = corners.firstIndex(where: { simd_distance($0, point) < epsilon }) { return found }
        corners.append(point)
        return corners.count - 1
    }

    /// Returns a huge square on a plane, wound clockwise seen from the side the normal faces
    /// (`BaseWindingForPlane`).
    ///
    /// - Parameters:
    ///   - normal: The plane's normal.
    ///   - distance: The plane's distance from the origin.
    /// - Returns: The square's four corners.
    static func baseWinding(normal: SIMD3<Double>, distance: Double) -> [SIMD3<Double>] {
        let axis = abs(normal.z) >= max(abs(normal.x), abs(normal.y)) ? 2 : abs(normal.x) >= abs(normal.y) ? 0 : 1
        var up: SIMD3<Double> = axis == 2 ? [1, 0, 0] : [0, 0, 1]
        up = simd_normalize(up - normal * simd_dot(up, normal)) * worldSize
        let right = simd_cross(up, normal)
        let origin = normal * distance
        return [origin - right + up, origin + right + up, origin + right - up, origin - right - up]
    }

    /// Returns the part of a polygon behind a plane (`ChopWindingInPlace`).
    ///
    /// - Parameters:
    ///   - polygon: The polygon's corners in order.
    ///   - normal: The plane's normal.
    ///   - distance: The plane's distance from the origin.
    /// - Returns: The corners of what is left, in the same order; empty when nothing is.
    static func clip(_ polygon: [SIMD3<Double>], normal: SIMD3<Double>, distance: Double) -> [SIMD3<Double>] {
        let heights = polygon.map { simd_dot($0, normal) - distance }
        guard heights.contains(where: { $0 > epsilon }) else { return polygon }
        guard heights.contains(where: { $0 < -epsilon }) else { return [] }
        var kept: [SIMD3<Double>] = []
        for index in polygon.indices {
            let next = (index + 1) % polygon.count
            let (height, nextHeight) = (heights[index], heights[next])
            if height <= epsilon { kept.append(polygon[index]) }
            let crosses = (height > epsilon && nextHeight < -epsilon) || (height < -epsilon && nextHeight > epsilon)
            if crosses {
                let fraction = height / (height - nextHeight)
                kept.append(polygon[index] + (polygon[next] - polygon[index]) * fraction)
            }
        }
        return kept
    }

    /// Returns a brush's bounds as id took them, from its first six sides, which q3map makes axial
    /// (`CM_BoundBrush`).
    ///
    /// - Parameter sides: The brush's side planes, at least six.
    /// - Returns: The box: −x, +x, −y, +y, −z and +z sides in that order.
    public static func axialBounds(of sides: [Plane]) -> Bounds? {
        guard sides.count >= MapBrush.axialSideCount else { return nil }
        return Bounds(
            minimum: Vector3(-sides[0].distance, -sides[2].distance, -sides[4].distance),
            maximum: Vector3(sides[1].distance, sides[3].distance, sides[5].distance))
    }
}
