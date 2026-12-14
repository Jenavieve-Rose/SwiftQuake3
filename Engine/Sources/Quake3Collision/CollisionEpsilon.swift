// SPDX-License-Identifier: GPL-2.0-or-later

/// The margins of the collision code, which decide what counts as touching.
///
/// The doubles are doubles in id's code too, because a C constant without an `f` is one. Sums with them have to
/// be made in double precision and rounded afterwards, or the last bit of a result differs.
///
/// ```swift
/// let fraction = Float((Double(startDistance) - CollisionEpsilon.surfaceClip) / Double(startDistance - endDistance))
/// ```
enum CollisionEpsilon {
    /// How far in front of a surface a trace stops, in world units (`SURFACE_CLIP_EPSILON`, `cm_local.h`).
    ///
    /// It keeps the position outside the surface after it has been rounded for the network.
    static let surfaceClip = 0.125

    /// How much larger a capsule's round parts are for traces than for position tests, in world units
    /// (`RADIUS_EPSILON`, `cm_trace.c`).
    static let sphereRadius: Float = 1

    /// How far from a plane a point of a triangle may be and still lie on it, in world units
    /// (`PLANE_TRI_EPSILON`, `cm_patch.h`).
    static let planeTriangle = 0.1

    /// How far apart the first and last points of a row may be where a curve closes, in world units along an axis
    /// (`WRAP_POINT_EPSILON`, `cm_patch.h`).
    static let wrapPoint = 0.1

    /// How far apart points may be that count as one, in world units along an axis (`POINT_EPSILON`, `cm_patch.c`).
    static let samePoint = 0.1

    /// How far apart two planes' normals may be when the planes count as one (`NORMAL_EPSILON`, `cm_patch.c`).
    static let samePlaneNormal = 0.0001

    /// How far apart two planes' distances may be when the planes count as one, in world units
    /// (`DIST_EPSILON`, `cm_patch.c`).
    static let samePlaneDistance = 0.02

    /// How far in front of a bevel a corner of its facet may be, in world units (`CM_AddFacetBevels`, `cm_patch.c`).
    static let bevelCorner = 0.1

    /// The shortest edge and the shortest cross product that give a bevel (`CM_AddFacetBevels`, `cm_patch.c`).
    static let shortestBevelEdge: Float = 0.5

    /// How far from a plane a corner may be and still count as on it when a facet is cut, in world units
    /// (the calls of `ChopWindingInPlace`, `cm_patch.c`).
    static let facetCut: Float = 0.1
}
