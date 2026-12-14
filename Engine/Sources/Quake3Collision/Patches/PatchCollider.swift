// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A flat piece of a curved surface (`facet_t`, `cm_patch.h`).
///
/// It is the part of a plane that its borders enclose. ``PatchCollider/facets`` has a surface's.
///
/// ```swift
/// let plane = collider.planes[facet.surfacePlane]
/// let borders = collider.borders[facet.borders]
/// ```
public struct PatchFacet: Equatable, Sendable {
    /// The index in ``PatchCollider/planes`` of the plane the facet lies in.
    public let surfacePlane: Int

    /// The facet's borders in ``PatchCollider/borders``, the facet's own plane turned round as the last.
    public let borders: Range<Int>
}

/// A plane that bounds a facet (`borderPlanes` and `borderInward`, `cm_patch.h`).
///
/// ``PatchFacet/borders`` lists a facet's.
///
/// ```swift
/// let plane = collider.planes[border.planeIndex]
/// ```
public struct PatchBorder: Equatable, Sendable {
    /// The index in ``PatchCollider/planes`` of the plane.
    public let planeIndex: Int

    /// A Boolean value that indicates whether the plane's front is the facet's side of it.
    public let isInward: Bool
}

/// What things collide with where a map has a curved surface (`patchCollide_t`, `cm_patch.c`).
///
/// The curve becomes flat facets. Each is bounded by planes at its edges, and by bevels that keep a large box from
/// sticking out past a sharp edge. ``CollisionMap`` makes one for each patch of a map.
///
/// ```swift
/// let collider = try PatchCollider(width: 3, height: 3, points: controlPoints)
/// ```
public struct PatchCollider: Equatable, Sendable {
    /// The number of planes that one surface can have (`MAX_PATCH_PLANES`, `cm_patch.h`).
    static let maximumPlaneCount = 2048

    /// The number of facets that one surface can have (`MAX_FACETS`, `cm_patch.h`).
    static let maximumFacetCount = 1024

    /// The planes of the facets and their borders, each once.
    public let planes: [Plane]

    /// The flat pieces.
    public let facets: [PatchFacet]

    /// The borders of every facet, one facet after the other.
    public let borders: [PatchBorder]

    /// Works out what to collide with for a curved surface (`CM_GeneratePatchCollide`).
    ///
    /// - Parameters:
    ///   - width: The number of control points in a row, odd and at least 3.
    ///   - height: The number of rows, odd and at least 3.
    ///   - points: The control points in rows, in world units.
    /// - Throws: `EngineError.drop(_:)` when the size isn't a patch's, or when the curve needs more points, planes
    ///   or facets than one surface can have.
    public init(width: Int, height: Int, points: [Vector3]) throws(EngineError) {
        var builder = PatchFacetBuilder(grid: try PatchGrid(width: width, height: height, points: points))
        try builder.build()
        planes = builder.planes.planes
        facets = builder.facets
        borders = builder.borders
    }
}
