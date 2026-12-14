// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// The capsule of a trace, as the line its ball moves along (`sphere_t`, `cm_local.h`).
///
/// ``MovingVolume/capsule`` has one when a capsule moves.
///
/// ```swift
/// let top = start + capsule.offset
/// ```
struct CapsuleShape {
    /// The ball's radius, in world units.
    var radius: Float

    /// Half the capsule's height, its round ends included, in world units.
    var halfHeight: Float

    /// The way from the capsule's middle to the centre of its upper ball.
    var offset: Vector3

    /// Creates the capsule that fills a box about the origin.
    ///
    /// - Parameter corner: The box's largest corner.
    init(filling corner: Vector3) {
        // id's choice for numbers that can't be compared is the width.
        radius = corner.x > corner.z ? corner.z : corner.x
        halfHeight = corner.z
        offset = Vector3(0, 0, corner.z - radius)
    }

    /// Turns the capsule (`CM_TransformedBoxTrace`, `cm_trace.c`).
    ///
    /// - Parameter rotation: The matrix that turns world directions into the model's.
    mutating func rotate(by rotation: Axis) {
        let length = halfHeight - radius
        // The sign of the second component is id's.
        offset = Vector3(rotation.forward.z * length, -rotation.left.z * length, rotation.up.z * length)
    }
}

/// What moves through a map and what it has hit so far (`traceWork_t`, `cm_local.h`).
///
/// The box is always centred on the origin here, which makes it work with planes that have been turned round.
///
/// ```swift
/// var volume = MovingVolume(query, start: query.start, end: query.end, capsule: nil)
/// map.trace(&volume, through: leaf, using: &workspace)
/// ```
struct MovingVolume {
    /// Where the middle of the box starts.
    var start: Vector3

    /// Where the middle of the box would end.
    var end: Vector3

    /// The box, centred on the origin.
    let box: Bounds

    /// The box round everywhere the volume can get, or `bounds` of `traceWork_t`.
    let reach: Bounds

    /// The capsule, or `nil` when a box moves.
    var capsule: CapsuleShape?

    /// The contents that stop the trace.
    let mask: ContentFlags

    /// The curved surfaces that stop the trace.
    let curves: TraceQuery.CurveOptions

    /// Where the model is, which id adds to the planes of capsules.
    let modelOrigin: Vector3

    /// A Boolean value that indicates whether the volume moves and has no size.
    let isPoint: Bool

    /// A Boolean value that indicates whether the start isn't the end.
    let isMoving: Bool

    /// What has been hit so far.
    var result: TraceResult

    /// Prepares a trace (the first half of `CM_Trace`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - query: What moves and what stops it.
    ///   - start: Where the trace starts, relative to the model.
    ///   - end: Where it ends.
    ///   - box: The box.
    ///   - capsule: The capsule when it has been turned already. Otherwise it is made from the box.
    init(_ query: TraceQuery, start: Vector3, end: Vector3, box: Bounds, capsule: CapsuleShape? = nil) {
        let (centred, centre) = box.centred
        self.box = centred
        self.start = start + centre
        self.end = end + centre
        self.capsule = query.shape == .capsule ? capsule ?? CapsuleShape(filling: centred.maximum) : nil
        mask = query.mask
        curves = query.curves
        modelOrigin = query.placement?.origin ?? .zero
        isMoving = start != end
        isPoint = isMoving && centred.minimum == .zero
        result = TraceResult(reaching: end)
        reach = Self.reach(from: self.start, to: self.end, box: centred, capsule: self.capsule)
    }

    /// Returns the box round a moving volume.
    ///
    /// - Parameters:
    ///   - start: Where its middle starts.
    ///   - end: Where its middle ends.
    ///   - box: The volume's box.
    ///   - capsule: The capsule when that is what moves.
    /// - Returns: The box.
    private static func reach(from start: Vector3, to end: Vector3, box: Bounds, capsule: CapsuleShape?) -> Bounds {
        let isForward = start .< end
        let low = end.replacing(with: start, where: isForward)
        let high = start.replacing(with: end, where: isForward)
        guard let capsule else { return Bounds(minimum: low + box.minimum, maximum: high + box.maximum) }
        // id's sums are in double precision here, because `fabs` gives a double.
        let offset = SIMD3<Double>(capsule.offset)
        let size = SIMD3<Double>(abs(offset.x), abs(offset.y), abs(offset.z))
        let radius = Double(capsule.radius)
        return Bounds(
            minimum: Vector3(SIMD3<Double>(low) - size - radius), maximum: Vector3(SIMD3<Double>(high) + size + radius))
    }

    /// Returns where the corner that reaches farthest against a plane's normal is, relative to the middle
    /// (`offsets`, `cm_local.h`).
    ///
    /// - Parameter plane: The plane.
    /// - Returns: The corner.
    func corner(towards plane: Plane) -> Vector3 {
        box.minimum.replacing(with: box.maximum, where: plane.normal .< 0)
    }

    /// Returns the points that stand for the volume in a test against a plane.
    ///
    /// The plane has to be moved out by the volume's size. For a capsule that size is its radius, and the points are
    /// the centres of the ball that is nearest to the plane.
    ///
    /// - Parameter normal: The plane's normal.
    /// - Returns: The start and the end.
    func path(towards normal: Vector3) -> (start: Vector3, end: Vector3) {
        guard let capsule else { return (start, end) }
        if normal.dot(capsule.offset) > 0 { return (start - capsule.offset, end - capsule.offset) }
        return (start + capsule.offset, end + capsule.offset)
    }
}

extension Bounds {
    /// The same box about the origin, and where its middle was.
    var centred: (box: Bounds, centre: Vector3) {
        let centre = (minimum + maximum) * 0.5
        return (Bounds(minimum: minimum - centre, maximum: maximum - centre), centre)
    }
}

/// The part of a trace's way that is inside a convex solid, while its planes are tested one by one.
///
/// ```swift
/// var overlap = SolidOverlap()
/// for plane in planes where !overlap.clip(from: start.dot(plane.normal), to: end.dot(plane.normal)) { return }
/// if overlap.enter < overlap.leave { stop(at: overlap.enter) }
/// ```
struct SolidOverlap {
    /// The result of testing one more plane.
    enum Step {
        /// The way is in front of the plane, so it misses the solid.
        case misses

        /// The plane makes no difference, or the way leaves the solid there.
        case continues

        /// The way enters the solid later than through every plane before.
        case enters
    }

    /// The part of the way before the solid, or −1 when no plane has been entered.
    private(set) var enter: Float = -1

    /// The part of the way up to the solid's end.
    private(set) var leave: Float = 1

    /// Tests a plane (`CM_CheckFacetPlane`, `cm_patch.c`, and the loops of `CM_TraceThroughBrush`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - start: How far the start is in front of the plane, in world units.
    ///   - end: How far the end is in front of it.
    /// - Returns: What the plane changes.
    mutating func clip(from start: Float, to end: Float) -> Step {
        if start > 0, Double(end) >= CollisionEpsilon.surfaceClip || end >= start { return .misses }
        if start <= 0, end <= 0 { return .continues }
        let length = Double(start - end)
        if start > end {
            let fraction = max(Float((Double(start) - CollisionEpsilon.surfaceClip) / length), 0)
            guard fraction > enter else { return .continues }
            enter = fraction
            return .enters
        }
        leave = min(leave, Float((Double(start) + CollisionEpsilon.surfaceClip) / length))
        return .continues
    }
}
