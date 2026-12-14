// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// A side of a solid (`cbrushside_t`, `cm_local.h`).
///
/// ``CollisionMap/sides`` has them all, with their planes, so that a trace reads one list.
///
/// ```swift
/// let depth = point.dot(side.plane.normal) - side.plane.distance
/// ```
public struct CollisionSide: Equatable, Sendable {
    /// The side's plane, whose normal points out of the solid.
    public let plane: Plane

    /// What the side's surface is like.
    public let surfaceFlags: SurfaceFlags
}

/// A convex solid that things collide with (`cbrush_t`, `cm_local.h`).
///
/// It is the space behind all of its sides.
///
/// ```swift
/// let sides = map.sides[brush.sides]
/// ```
public struct CollisionBrush: Equatable, Sendable {
    /// The number of sides that only repeat ``bounds``, which come first in ``sides``.
    static let axialSideCount = 6

    /// The solid's sides in ``CollisionMap/sides``.
    public let sides: Range<Int>

    /// What fills the solid.
    public let contents: ContentFlags

    /// The box round the solid, in world units, from its axial sides (`CM_BoundBrush`, `cm_load.c`).
    public let bounds: Bounds
}

/// A curved surface that things collide with (`cPatch_t`, `cm_local.h`).
///
/// ``CollisionMap/patches`` has a map's.
///
/// ```swift
/// let facetCount = patch.collider.facets.count
/// ```
public struct CollisionPatch: Equatable, Sendable {
    /// The surface's index in `BSPFile.surfaces`.
    public let surfaceIndex: Int

    /// What the surface stops, as for a solid.
    public let contents: ContentFlags

    /// What the surface is like.
    public let surfaceFlags: SurfaceFlags

    /// The surface's shape.
    public let collider: PatchCollider
}

/// What is in one place: a region of the world or a part that moves (`cLeaf_t`, `cm_local.h`).
///
/// ``CollisionMap/leafs`` has the world's.
///
/// ```swift
/// let cluster = map.leafs[map.leafIndex(at: eye)].cluster
/// ```
public struct CollisionLeaf: Equatable, Sendable {
    /// The group of leafs this one is seen with, or −1 when nothing can be in it.
    public let cluster: Int

    /// The area the leaf is in, or −1 for none.
    public let area: Int

    /// The entries of the leaf's solids in the map's list of brushes.
    let brushes: Range<Int>

    /// The entries of the leaf's curves in the map's list of patches.
    let patches: Range<Int>
}

/// A part of a map that moves as one, such as a door (`cmodel_t`, `cm_local.h`).
struct CollisionSubmodel: Equatable, Sendable {
    /// The box round the model where the map has it, one unit larger on every side than in the file.
    let bounds: Bounds

    /// What the model is made of.
    let leaf: CollisionLeaf
}
