// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension PatchCollider {
    /// Moves a volume through the surface (`CM_TraceThroughPatchCollide`, `cm_patch.c`).
    ///
    /// The result gets the plane that was hit. What the surface is like is for the caller to add.
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - workspace: Scratch memory.
    func trace(_ volume: inout MovingVolume, using workspace: inout TraceWorkspace) {
        if volume.isPoint { return tracePoint(&volume, using: &workspace) }
        for facet in facets { trace(&volume, through: facet) }
    }

    /// Moves a box or a capsule through a facet.
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - facet: The facet.
    private func trace(_ volume: inout MovingVolume, through facet: PatchFacet) {
        var overlap = SolidOverlap()
        var hit: (normal: Vector3, distance: Float)?
        let surface = volume.movedSurface(planes[facet.surfacePlane])
        switch volume.clip(&overlap, by: surface) {
        case .misses: return
        case .continues: break
        case .enters: hit = surface
        }
        // The border that the volume enters through, when it isn't the surface.
        var entry: Int?
        for index in facet.borders {
            let border = volume.movedBorder(planes[borders[index].planeIndex], isInward: borders[index].isInward)
            switch volume.clip(&overlap, by: border) {
            case .misses: return
            case .continues: break
            case .enters:
                hit = border
                entry = index
            }
        }
        // The last border is the back of the facet, which stops nothing.
        guard entry != facet.borders.upperBound - 1, let hit,
            overlap.enter < overlap.leave, overlap.enter < volume.result.fraction
        else { return }
        volume.result.fraction = overlap.enter
        volume.result.plane = Plane(normal: hit.normal, distance: hit.distance)
    }

    /// Moves a point through the surface, whose facets have no thickness (`CM_TracePointThroughPatchCollide`,
    /// `cm_patch.c`).
    ///
    /// - Parameters:
    ///   - volume: The point.
    ///   - workspace: Scratch memory.
    private func tracePoint(_ volume: inout MovingVolume, using workspace: inout TraceWorkspace) {
        guard volume.curves.contains(.points) else { return }
        workspace.crossings.removeAll(keepingCapacity: true)
        for plane in planes {
            let (start, end) = volume.pointHeights(above: plane)
            let fraction = start == end ? TraceWorkspace.PlaneCrossing.never : start / (start - end)
            let ahead = fraction <= 0 ? TraceWorkspace.PlaneCrossing.never : fraction
            workspace.crossings.append(
                TraceWorkspace.PlaneCrossing(startsInFront: !(start <= 0), fraction: ahead))
        }
        for facet in facets {
            let crossing = workspace.crossings[facet.surfacePlane]
            guard crossing.startsInFront, !(crossing.fraction > volume.result.fraction) else { continue }
            // The point crosses the facet when it is inside every border at that moment.
            let isInside = facet.borders.allSatisfy { index in
                let border = workspace.crossings[borders[index].planeIndex]
                return border.startsInFront != borders[index].isInward
                    ? !(border.fraction > crossing.fraction) : !(border.fraction < crossing.fraction)
            }
            guard isInside else { continue }
            let plane = planes[facet.surfacePlane]
            let (start, end) = volume.pointHeights(above: plane)
            let fraction = Float((Double(start) - CollisionEpsilon.surfaceClip) / Double(start - end))
            volume.result.fraction = fraction < 0 ? 0 : fraction
            volume.result.plane = plane
        }
    }

    /// Returns whether a volume that stands still is in the surface (`CM_PositionTestInPatchCollide`, `cm_patch.c`).
    ///
    /// - Parameter volume: The volume.
    /// - Returns: `true` when it touches a facet.
    func contains(_ volume: MovingVolume) -> Bool {
        facets.contains { facet in
            guard !volume.isInFront(of: volume.movedSurface(planes[facet.surfacePlane])) else { return false }
            return facet.borders.allSatisfy { index in
                let plane = planes[borders[index].planeIndex]
                return !volume.isInFront(of: volume.movedBorder(plane, isInward: borders[index].isInward))
            }
        }
    }
}

extension MovingVolume {
    /// A plane that has been moved out by the volume's size, so that the volume can be taken as a point.
    fileprivate typealias MovedPlane = (normal: Vector3, distance: Float)

    /// Returns a facet's plane moved out by the volume's size.
    ///
    /// - Parameter plane: The plane.
    /// - Returns: The moved plane.
    fileprivate func movedSurface(_ plane: Plane) -> MovedPlane {
        if let capsule { return (plane.normal, plane.distance + capsule.radius) }
        return (plane.normal, plane.distance - corner(towards: plane).dot(plane.normal))
    }

    /// Returns a border's plane, turned to face out of the facet and moved out by the volume's size.
    ///
    /// - Parameters:
    ///   - plane: The plane.
    ///   - isInward: A Boolean value that indicates whether the plane faces the facet and has to be turned.
    /// - Returns: The moved plane.
    fileprivate func movedBorder(_ plane: Plane, isInward: Bool) -> MovedPlane {
        let normal = isInward ? plane.normal.negated : plane.normal
        let distance = isInward ? -plane.distance : plane.distance
        if let capsule { return (normal, distance + capsule.radius) }
        // The box is centred, so the opposite corner is as far away.
        return (normal, distance + abs(corner(towards: plane).dot(normal)))
    }

    /// Tests a moved plane.
    ///
    /// - Parameters:
    ///   - overlap: The part of the way inside the planes tested before.
    ///   - plane: The plane.
    /// - Returns: What the plane changes.
    fileprivate func clip(_ overlap: inout SolidOverlap, by plane: MovedPlane) -> SolidOverlap.Step {
        let (start, end) = path(towards: plane.normal)
        return overlap.clip(
            from: start.dot(plane.normal) - plane.distance, to: end.dot(plane.normal) - plane.distance)
    }

    /// Returns whether the volume starts in front of a moved plane.
    ///
    /// - Parameter plane: The plane.
    /// - Returns: `true` when it doesn't touch it.
    fileprivate func isInFront(of plane: MovedPlane) -> Bool {
        plane.normal.dot(path(towards: plane.normal).start) - plane.distance > 0
    }

    /// Returns how far in front of a plane a point starts and ends.
    ///
    /// - Parameter plane: The plane.
    /// - Returns: The distances in world units.
    fileprivate func pointHeights(above plane: Plane) -> (start: Float, end: Float) {
        let offset = corner(towards: plane).dot(plane.normal)
        return (
            start.dot(plane.normal) - plane.distance + offset, end.dot(plane.normal) - plane.distance + offset
        )
    }
}
