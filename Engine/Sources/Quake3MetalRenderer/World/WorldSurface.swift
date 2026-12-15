// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// A surface of the world as the renderer keeps it (`msurface_t`, `tr_local.h`).
///
/// ``RenderWorld`` makes one for each surface of the map, in the map's order, so a surface's index is its number
/// in the BSP file. The material is the one id's `ShaderForShaderNum` picks for the surface's light, and the
/// fog's index counts from 1, 0 meaning no fog, as id's `fogIndex` does.
///
/// ```swift
/// for index in world.submodels[0].surfaces where world.surfaces[index].fogIndex == 0 { draw(index) }
/// ```
public struct WorldSurface: Equatable, Sendable {
    /// The material the surface is drawn with.
    public let material: MaterialHandle

    /// The fog volume around the surface: an index into ``RenderWorld/fogs``, 0 for none.
    public let fogIndex: Int

    /// The geometry.
    public let shape: WorldSurfaceShape
}

/// The geometry of a world surface, one case for each of id's surface types.
public enum WorldSurfaceShape: Equatable, Sendable {
    /// A flat polygon (`srfSurfaceFace_t`, `SF_FACE`).
    case face(WorldFace)

    /// A curved patch, tessellated at load (`srfGridMesh_t`, `SF_GRID`).
    case grid(PatchGrid)

    /// Triangles made by the map compiler, such as terrain or a model built into the map (`srfTriangles_t`,
    /// `SF_TRIANGLES`).
    case triangles(WorldTriangles)

    /// A flare (`srfFlare_t`, `SF_FLARE`), drawn from Phase 11.
    case flare(WorldFlare)

    /// A patch whose material is `nodraw`, kept for clipping only (`SF_SKIP`).
    case skipped
}

/// A flat polygon of the world (`srfSurfaceFace_t`).
///
/// Every vertex's normal is the plane's, as `RB_SurfaceFace` draws it; the colours are shifted for overbright
/// (`R_ColorShiftLightingBytes`).
public struct WorldFace: Equatable, Sendable {
    /// The plane the polygon lies in; its distance goes through the first vertex.
    public let plane: Plane

    /// The vertices, at most 64 (`MAX_FACE_POINTS`).
    public let vertices: [DrawVertex]

    /// Three indexes into ``vertices`` for each triangle.
    public let indexes: [Int32]
}

/// Triangles of the world (`srfTriangles_t`).
public struct WorldTriangles: Equatable, Sendable {
    /// The box round every vertex.
    public let bounds: Bounds

    /// The vertices, with colours shifted for overbright.
    public let vertices: [DrawVertex]

    /// Three indexes into ``vertices`` for each triangle.
    public let indexes: [Int32]
}

/// A flare of the world (`srfFlare_t`).
public struct WorldFlare: Equatable, Sendable {
    /// The flare's centre.
    public let origin: Vector3

    /// The flare's red, green and blue.
    public let colour: Vector3

    /// The direction the flare faces.
    public let normal: Vector3
}

/// A brush model of the map, the world itself first (`bmodel_t`).
///
/// The cgame asks for one by the name `*n`; doors, platforms and other movers draw them.
public struct WorldSubmodel: Equatable, Sendable {
    /// The box round the model, in its own space.
    public let bounds: Bounds

    /// The indexes of its surfaces in ``RenderWorld/surfaces``.
    public let surfaces: Range<Int>
}

/// A fog volume of the world (`fog_t`).
///
/// Index 0 of ``RenderWorld/fogs`` is an empty volume for surfaces without fog; drawing fog is Phase 11.
public struct WorldFog: Equatable, Sendable {
    /// The brush's number in the map.
    public let brushIndex: Int

    /// The axial box of the brush, from its first six sides.
    public let bounds: Bounds

    /// The material's fog, or `nil` when it has none.
    public let parameters: MaterialFog?

    /// The fog's colour scaled by the identity light, as bytes (`colorInt`).
    public let colour: SIMD4<UInt8>

    /// The texture-coordinate scale for the distance into the fog, `1 / (8 · depthForOpaque)`.
    public let distanceScale: Float

    /// The fog's visible surface as a plane facing into the fog (normal in `xyz`, distance in `w`), or `nil`
    /// when the fog has none.
    public let surface: SIMD4<Float>?
}

/// A node or leaf of the world's tree (`mnode_t`).
///
/// ``RenderWorld/nodes`` holds the map's decision nodes, then its leaves, as id's `R_LoadNodesAndLeafs` puts
/// them in one array. A node's children and parent are indexes into that array.
public struct WorldNode: Equatable, Sendable {
    /// The box round everything under the node, from the map's whole numbers.
    public let bounds: Bounds

    /// The index of the splitting plane in ``RenderWorld/planes``, or `nil` for a leaf.
    public let planeIndex: Int?

    /// The front child, then the back, for a decision node; both 0 for a leaf.
    public let children: SIMD2<Int>

    /// The leaf's visibility cluster, or -1 outside the map; 0 for a decision node.
    public let cluster: Int

    /// The leaf's area for area masks; 0 for a decision node.
    public let area: Int

    /// The leaf's range in ``RenderWorld/markSurfaces``; empty for a decision node.
    public let markSurfaces: Range<Int>

    /// The index of the node above, or `nil` for the root.
    public internal(set) var parent: Int?

    /// A Boolean value that indicates whether the node is a leaf.
    public var isLeaf: Bool { planeIndex == nil }
}
