// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Foundation
import simd

/// The world's surfaces that cast shadows through volumetric fog, as triangles in world space (doc D-21).
///
/// Made once when a map loads, from the surfaces of the world itself (submodel 0): planar faces, triangle soups and
/// patches at their full detail. Brush models (doors, platforms) move, so they are drawn each frame with the other
/// moving things instead. A surface casts when its material is opaque and draws something solid (see
/// ``castsShadow(_:)``). ``ShadowMaps`` keeps the triangles on the GPU: it draws them all into the sun's static map
/// once, and, each frame, the ones near each shadowed light (``surfaces`` says which) into that light's maps.
///
/// ```swift
/// let casters = ShadowCasters(world: world, registry: materials)
/// let near = casters.surfaces.filter { $0.isNear(origin, radius: radius) }
/// ```
public struct ShadowCasters: Sendable {
    /// One casting surface: its box and its triangles' place in ``ShadowCasters/indices``.
    public struct Surface: Equatable, Sendable {
        /// The box around the surface's points, in world units.
        public var bounds: Bounds

        /// The surface's indexes in ``ShadowCasters/indices``, three for each triangle.
        public var indices: Range<Int>

        /// Returns `true` if the surface's box comes within `radius` of `origin`; otherwise, `false`.
        ///
        /// - Parameters:
        ///   - origin: The sphere's centre, in world units.
        ///   - radius: The sphere's radius, in world units.
        /// - Returns: Whether the box and the sphere meet.
        public func isNear(_ origin: Vector3, radius: Float) -> Bool {
            let nearest = simd_clamp(origin, bounds.minimum, bounds.maximum)
            return simd_length_squared(nearest - origin) <= radius * radius
        }
    }

    /// The corners of the triangles, in world units, each with w set to 1.
    public private(set) var points: [SIMD4<Float>] = []

    /// Three indexes into ``points`` for each triangle.
    public private(set) var indices: [UInt32] = []

    /// The casting surfaces, in the world's order.
    public private(set) var surfaces: [Surface] = []

    /// The box around every point, or ``Bounds/empty`` when nothing casts.
    public private(set) var bounds = Bounds.empty

    /// The tree of boxes over ``surfaces``, which ``firstHit(from:along:within:)`` walks.
    public private(set) var tree = ShadowCasterTree(surfaces: [])

    /// Collects the shadow-casting triangles of a world.
    ///
    /// - Parameters:
    ///   - world: The loaded world.
    ///   - registry: The materials its surfaces use.
    public init(world: RenderWorld, registry: MaterialRegistry) {
        let range = world.submodels.first?.surfaces ?? 0..<0
        for surface in world.surfaces[range] where Self.castsShadow(registry[surface.material]) {
            let first = indices.count
            var box = Bounds.empty
            switch surface.shape {
            case .face(let face):
                add(face.vertices, indexes: face.indexes, to: &box)
            case .triangles(let triangles):
                add(triangles.vertices, indexes: triangles.indexes, to: &box)
            case .grid(let grid):
                // An error of 0 keeps every row and column: the maps are drawn from no single viewpoint.
                for chunk in grid.tessellated(lodError: 0) { add(chunk.vertices, indexes: chunk.indexes, to: &box) }
            case .flare, .skipped:
                break
            }
            if indices.count > first { surfaces.append(Surface(bounds: box, indices: first..<indices.count)) }
        }
        tree = ShadowCasterTree(surfaces: surfaces)
    }

    /// Returns `true` if a material's surfaces cast shadows; otherwise, `false`.
    ///
    /// A surface casts when its material sorts as opaque, has a first stage that neither blends nor tests alpha,
    /// and is neither sky, fog, a portal nor drawn without depth. Alpha-tested surfaces (grates, leaves) don't
    /// cast, because the shadow maps are drawn without their textures.
    ///
    /// - Parameter material: The material.
    /// - Returns: Whether it casts.
    public static func castsShadow(_ material: Material) -> Bool {
        guard material.sky == nil, material.sort <= MaterialSort.opaque, material.portalRange == 0,
            !material.contentFlags.contains(.fog), let first = material.stages.first
        else { return false }
        return !first.blends && first.alphaTest == nil && first.writesDepth
    }

    /// Adds a surface's triangles.
    ///
    /// - Parameters:
    ///   - vertices: The surface's points.
    ///   - indexes: Three indexes into `vertices` for each triangle.
    ///   - box: The surface's box, which grows to hold the points.
    private mutating func add(_ vertices: [DrawVertex], indexes: [Int32], to box: inout Bounds) {
        let first = UInt32(points.count)
        for vertex in vertices {
            points.append(SIMD4(vertex.position, 1))
            bounds.insert(vertex.position)
            box.insert(vertex.position)
        }
        indices += indexes.prefix(indexes.count / 3 * 3).map { first + UInt32($0) }
    }
}
