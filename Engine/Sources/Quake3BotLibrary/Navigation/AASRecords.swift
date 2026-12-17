// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/aasfile.h (`aas_bbox_t`, `aas_plane_t`, `aas_edge_t`, `aas_face_t`, `aas_area_t`,
// `aas_areasettings_t`, `aas_reachability_t`, `aas_node_t`, `aas_portal_t`, `aas_cluster_t`)

public import Quake3Foundation

/// A box a player can have, as the file lists them (`aas_bbox_t`).
///
/// The compiler writes one box for each way of being present: standing (``AASPresence/normal``) and crouching
/// (``AASPresence/crouch``). The library itself uses fixed boxes of the same sizes, so these are read and kept but
/// not consulted.
///
/// ```swift
/// for box in world.file.boundingBoxes where box.presence.contains(.crouch) { print(box.maxs.z) }
/// ```
public struct AASBoundingBox: Sendable, Equatable {
    /// The ways of being present the box is for.
    public var presence: AASPresence

    /// Flags the file keeps with the box, which nothing reads.
    public var flags: Int32

    /// The lower corner, relative to the origin.
    public var mins: Vector3

    /// The upper corner, relative to the origin.
    public var maxs: Vector3
}

/// A plane of the file, which the tree, the faces and the reachabilities refer to by index (`aas_plane_t`).
///
/// Planes come in pairs, each followed by its opposite, so that `index ^ 1` is the plane facing the other way.
///
/// ```swift
/// let plane = world.file.planes[Int(world.file.nodes[1].plane)]
/// let isInFront = point.dot(plane.normal) - plane.distance >= 0
/// ```
public struct AASPlane: Sendable, Equatable {
    /// The plane's unit normal.
    public var normal: Vector3

    /// The distance from the origin along the normal: points on the plane have `point.dot(normal) == distance`.
    public var distance: Float

    /// The plane's kind as the compiler wrote it, which the traces don't use.
    public var type: Int32
}

/// An edge between two vertexes of the file (`aas_edge_t`).
///
/// Faces don't name edges directly: a face's edges are a run of the file's edge index, where a negative entry
/// names the edge `-entry` walked from its end to its start. Optimised files, such as the shipped ones, keep
/// only the dummy edge 0.
///
/// ```swift
/// let entry = world.file.edgeIndex[Int(face.firstEdge)]
/// let edge = world.file.edges[Int(entry.magnitude)]
/// ```
public struct AASEdge: Sendable, Equatable {
    /// The index of the vertex the edge starts at.
    public var start: Int32

    /// The index of the vertex the edge ends at.
    public var end: Int32

    /// Returns the edge's two vertexes, the first first: reversed for an edge that the edge index names with a
    /// negative number.
    ///
    /// - Parameter isReversed: Whether the edge index's number was negative.
    /// - Returns: The first and second vertex's indexes.
    func vertexes(reversed isReversed: Bool) -> (first: Int32, second: Int32) {
        isReversed ? (end, start) : (start, end)
    }
}

/// A face that bounds an area and often separates it from another (`aas_face_t`).
///
/// An area's faces are a run of the file's face index, where a negative entry names the face `-entry` seen from
/// behind. Its edges are ``edgeCount`` entries of the edge index from ``firstEdge``.
///
/// ```swift
/// let face = world.file.faces[Int(world.file.faceIndex[Int(area.firstFace)].magnitude)]
/// let isFloor = face.flags.contains(.ground)
/// ```
public struct AASFace: Sendable, Equatable {
    /// The index of the plane the face is in.
    public var plane: Int32

    /// What the face is.
    public var flags: AASFaceFlags

    /// The number of edges round the face.
    public var edgeCount: Int32

    /// The first of the face's entries in the edge index.
    public var firstEdge: Int32

    /// The area in front of the face, on the side its plane's normal points to.
    public var frontArea: Int32

    /// The area behind the face, or 0 for solid.
    public var backArea: Int32
}

/// A convex area, bounded by faces (`aas_area_t`).
///
/// Areas are numbered from 1; area 0 is a dummy. What the area is, as opposed to its shape, is in the
/// ``AASAreaSettings`` of the same number.
///
/// ```swift
/// let area = world.file.areas[Int(world.areaNumber(at: origin, engine: engine))]
/// ```
public struct AASArea: Sendable, Equatable {
    /// The area's own number.
    public var number: Int32

    /// The number of faces round the area.
    public var faceCount: Int32

    /// The first of the area's entries in the face index.
    public var firstFace: Int32

    /// The lower corner of the box round the area.
    public var mins: Vector3

    /// The upper corner of the box round the area.
    public var maxs: Vector3

    /// A point in the middle of the area.
    public var center: Vector3
}

/// What an area is and how it joins the rest, kept apart from its shape (`aas_areasettings_t`).
///
/// The settings of area `n` are `areaSettings[n]`. Routing reads the cluster numbers; the reachabilities that
/// leave the area are ``reachableAreaCount`` records from ``firstReachableArea``.
///
/// ```swift
/// let settings = world.file.areaSettings[Int(area)]
/// let isWater = settings.contents.contains(.water)
/// ```
public struct AASAreaSettings: Sendable, Equatable {
    /// What fills the area, and the mover model it belongs to.
    public var contents: AASAreaContents

    /// What the area holds, for routing.
    public var flags: AASAreaFlags

    /// The ways a player can be present in the area.
    public var presence: AASPresence

    /// The cluster the area is in, or minus the number of the portal it is.
    public var cluster: Int32

    /// The area's number within its cluster.
    public var clusterAreaNumber: Int32

    /// The number of reachabilities that leave the area.
    public var reachableAreaCount: Int32

    /// The index of the first of them in the reachabilities.
    public var firstReachableArea: Int32
}

/// A way from one area into another (`aas_reachability_t`).
///
/// The compiler finds each way and how long it takes; the move goes from ``start`` in the area that owns the
/// record to ``end`` in ``area``. On disk the record ends in two bytes of padding, which are skipped.
///
/// ```swift
/// let reach = world.file.reachabilities[Int(settings.firstReachableArea)]
/// if reach.travel == .walk { print(reach.travelTime) }
/// ```
public struct AASReachability: Sendable, Equatable {
    /// The area it reaches.
    public var area: Int32

    /// The face it passes through towards that area.
    public var face: Int32

    /// The edge it passes over towards that area.
    public var edge: Int32

    /// Where the move starts.
    public var start: Vector3

    /// Where the move ends.
    public var end: Vector3

    /// The travel in the low 24 bits (``AASTravel``) and ``AASTravelFlags`` above.
    public var travelType: Int32

    /// How long the move takes, in hundredths of a second.
    public var travelTime: UInt16

    /// The travel, or `nil` for a number no travel has.
    public var travel: AASTravel? { AASTravel(rawValue: travelType & AASTravel.mask) }

    /// The teams the way is closed to.
    public var travelFlags: AASTravelFlags { AASTravelFlags(rawValue: travelType & ~AASTravel.mask) }
}

/// A node of the tree that divides the world into areas (`aas_node_t`).
///
/// Each child is another node when positive, the area `-child` when negative, and solid when 0. Node 0 is a
/// dummy, and the tree starts at node 1.
///
/// ```swift
/// let node = world.file.nodes[1]
/// let child = node.child(back: point.dot(world.file.planes[Int(node.plane)].normal) < 0)
/// ```
public struct AASNode: Sendable, Equatable {
    /// The index of the plane that divides the node.
    public var plane: Int32

    /// What lies in front of the plane.
    public var front: Int32

    /// What lies behind the plane.
    public var back: Int32

    /// Returns the child on one side.
    ///
    /// - Parameter isBack: Whether the side is behind the plane.
    /// - Returns: The child: a node, an area as a negative number, or 0 for solid.
    func child(back isBack: Bool) -> Int32 { isBack ? back : front }
}

/// An area that joins two clusters (`aas_portal_t`).
///
/// Routing goes from cluster to cluster through portals; a portal area's settings give minus the portal's
/// number as their cluster. Portal 0 is a dummy.
///
/// ```swift
/// for portal in world.file.portals.dropFirst() { print(portal.frontCluster, portal.backCluster) }
/// ```
public struct AASPortal: Sendable, Equatable {
    /// The area that is the portal.
    public var area: Int32

    /// The cluster in front of it.
    public var frontCluster: Int32

    /// The cluster behind it.
    public var backCluster: Int32

    /// The portal's area number within the front cluster.
    public var frontClusterAreaNumber: Int32

    /// The portal's area number within the back cluster.
    public var backClusterAreaNumber: Int32
}

/// A group of areas that routing treats as one, joined to others by portals (`aas_cluster_t`).
///
/// Its portals are ``portalCount`` entries of the file's portal index from ``firstPortal``. Cluster 0 is a
/// dummy.
///
/// ```swift
/// let cluster = world.file.clusters[Int(world.cluster(ofArea: area, engine: engine))]
/// ```
public struct AASCluster: Sendable, Equatable {
    /// The number of areas in the cluster.
    public var areaCount: Int32

    /// The number of them that have reachabilities.
    public var reachabilityAreaCount: Int32

    /// The number of portals round the cluster.
    public var portalCount: Int32

    /// The first of them in the portal index.
    public var firstPortal: Int32
}
