// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension CollisionMap {
    /// Moves a volume through a solid (`CM_TraceThroughBrush`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - brush: The solid.
    func trace(_ volume: inout MovingVolume, through brush: CollisionBrush) {
        var test = BrushTest()
        for index in brush.sides {
            let side = sides[index]
            guard test.clip(volume, by: side.plane, surfaceFlags: side.surfaceFlags) else { return }
        }
        test.finish(&volume, contents: brush.contents)
    }

    /// Tests whether a volume that stands still is in a solid (`CM_TestBoxInBrush`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - brush: The solid.
    func testPosition(of volume: inout MovingVolume, in brush: CollisionBrush) {
        guard volume.reaches(brush.bounds) else { return }
        // The box has settled the axial sides.
        for index in brush.sides.dropFirst(CollisionBrush.axialSideCount)
        where volume.heights(above: sides[index].plane).start > 0 { return }
        volume.result.block(by: brush.contents)
    }
}

/// A solid that is being tested against a moving volume, side by side (`CM_TraceThroughBrush`, `cm_trace.c`).
private struct BrushTest {
    /// The part of the way that is in the solid.
    private var overlap = SolidOverlap()

    /// A Boolean value that indicates whether the start is in front of some side.
    private var startsOutside = false

    /// A Boolean value that indicates whether the end is in front of some side.
    private var endsOutside = false

    /// The side that the way enters through.
    private var entry: (plane: Plane, surfaceFlags: SurfaceFlags)?

    /// Tests a side.
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - plane: The side's plane.
    ///   - surfaceFlags: What the side is like.
    /// - Returns: `false` when the way misses the solid.
    mutating func clip(_ volume: MovingVolume, by plane: Plane, surfaceFlags: SurfaceFlags) -> Bool {
        let (start, end) = volume.heights(above: plane)
        if start > 0 { startsOutside = true }
        if end > 0 { endsOutside = true }
        switch overlap.clip(from: start, to: end) {
        case .misses: return false
        case .continues: break
        case .enters: entry = (plane, surfaceFlags)
        }
        return true
    }

    /// Notes in the result what the way hits, after the last side.
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - contents: What fills the solid.
    func finish(_ volume: inout MovingVolume, contents: ContentFlags) {
        guard startsOutside else {
            volume.result.startsInSolid = true
            if !endsOutside { volume.result.block(by: contents) }
            return
        }
        guard let entry, overlap.enter < overlap.leave, overlap.enter < volume.result.fraction else { return }
        volume.result.fraction = overlap.enter
        volume.result.plane = entry.plane
        volume.result.surfaceFlags = entry.surfaceFlags
        volume.result.contents = contents
    }
}

extension MovingVolume {
    /// Returns how far in front of a plane the volume's nearest part is at the start and at the end.
    ///
    /// - Parameter plane: The plane.
    /// - Returns: The distances in world units, negative behind the plane.
    fileprivate func heights(above plane: Plane) -> (start: Float, end: Float) {
        let distance: Float
        if let capsule {
            distance = plane.distance + capsule.radius
        } else {
            distance = plane.distance - corner(towards: plane).dot(plane.normal)
        }
        let (start, end) = path(towards: plane.normal)
        return (start.dot(plane.normal) - distance, end.dot(plane.normal) - distance)
    }

    /// Returns whether the volume touches a box.
    ///
    /// - Parameter bounds: The box.
    /// - Returns: `true` when it does, also when only their surfaces meet.
    fileprivate func reaches(_ bounds: Bounds) -> Bool {
        !(any(reach.minimum .> bounds.maximum) || any(reach.maximum .< bounds.minimum))
    }

    /// Moves the volume through a box, or tests whether it is in it (`CM_TempBoxModel`, `cm_load.c`).
    ///
    /// - Parameter bounds: The box, which counts as a body.
    mutating func run(against bounds: Bounds) {
        guard mask.contains(.body) else { return }
        guard isMoving else {
            if reaches(bounds) { result.block(by: .body) }
            return
        }
        var test = BrushTest()
        for axis in 0..<3 {
            for direction in [1, -1] as InlineArray<2, Float> {
                var normal = Vector3.zero
                normal[axis] = direction
                let distance = direction > 0 ? bounds.maximum[axis] : -bounds.minimum[axis]
                let plane = Plane(normal: normal, distance: distance)
                guard test.clip(self, by: plane, surfaceFlags: []) else { return }
            }
        }
        test.finish(&self, contents: .body)
    }
}
