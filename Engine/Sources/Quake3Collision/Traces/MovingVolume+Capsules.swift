// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension MovingVolume {
    /// Moves the volume through a capsule, or tests whether it is in it (the cases for `CAPSULE_MODEL_HANDLE` of
    /// `CM_Trace`, `cm_trace.c`).
    ///
    /// - Parameter bounds: The box that the capsule fills.
    mutating func run(againstCapsuleIn bounds: Bounds) {
        guard let moving = capsule else { return runBox(againstCapsuleIn: bounds) }
        if isMoving {
            trace(moving, throughCapsuleIn: bounds)
        } else {
            testPosition(of: moving, inCapsuleIn: bounds)
        }
    }

    /// Runs a box against a capsule (`CM_TraceBoundingBoxThroughCapsule` and `CM_TestBoundingBoxInCapsule`,
    /// `cm_trace.c`).
    ///
    /// The two change places: the capsule moves through the box.
    ///
    /// - Parameter bounds: The box that the capsule fills.
    private mutating func runBox(againstCapsuleIn bounds: Bounds) {
        let (size, centre) = bounds.centred
        // id leaves the box round the way as it is, so a position test of a capsule away from its model's origin
        // looks in the wrong place.
        start -= centre
        end -= centre
        capsule = CapsuleShape(filling: size.maximum)
        run(against: box)
    }

    /// Tests whether a capsule is in another (`CM_TestCapsuleInCapsule`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - moving: The volume's capsule.
    ///   - bounds: The box that the other capsule fills.
    private mutating func testPosition(of moving: CapsuleShape, inCapsuleIn bounds: Bounds) {
        let (size, centre) = bounds.centred
        let fixed = CapsuleShape(filling: size.maximum)
        let top = start + moving.offset
        let bottom = start - moving.offset
        let reach = moving.radius + fixed.radius
        let offset = Vector3(0, 0, size.maximum.z - fixed.radius)
        for ball in [centre + offset, centre - offset] as InlineArray<2, Vector3> {
            if (ball - top).squaredLength < reach * reach { result.block(by: nil) }
            if (ball - bottom).squaredLength < reach * reach { result.block(by: nil) }
        }
        // id goes on to compare the capsules' sides. It looks for a height above the upper ball and below the lower
        // one, so nothing is found that the balls haven't given.
    }

    /// Moves a capsule through another (`CM_TraceCapsuleThroughCapsule`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - moving: The volume's capsule.
    ///   - bounds: The box that the other capsule fills.
    private mutating func trace(_ moving: CapsuleShape, throughCapsuleIn bounds: Bounds) {
        let margin = CollisionEpsilon.sphereRadius
        if any(reach.minimum .> bounds.maximum + margin) || any(reach.maximum .< bounds.minimum - margin) { return }
        let (size, centre) = bounds.centred
        let fixed = CapsuleShape(filling: size.maximum)
        let offset = Vector3(0, 0, size.maximum.z - fixed.radius)
        let radius = fixed.radius + moving.radius
        if start.x != end.x || start.y != end.y {
            // Both heights without the round ends.
            let halfHeight = fixed.halfHeight + moving.halfHeight - radius
            if halfHeight > 0 { traceThroughCylinder(at: centre, radius: radius, halfHeight: halfHeight) }
        }
        traceThroughSphere(
            at: centre + offset, radius: radius, from: start - moving.offset, to: end - moving.offset)
        traceThroughSphere(
            at: centre - offset, radius: radius, from: start + moving.offset, to: end + moving.offset)
    }

    /// Moves a point through a ball (`CM_TraceThroughSphere`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - centre: The ball's centre.
    ///   - radius: The ball's radius, in world units.
    ///   - start: Where the point starts.
    ///   - end: Where the point ends.
    private mutating func traceThroughSphere(at centre: Vector3, radius: Float, from start: Vector3, to end: Vector3) {
        if (start - centre).squaredLength < radius * radius {
            return blockAtStart(isAllSolid: (end - centre).squaredLength < radius * radius)
        }
        var direction = end - start
        let length = direction.normalize()
        let nearest = centre.squaredDistance(fromLineBetween: start, and: end, direction: direction)
        guard !Self.misses(radius, nearest: nearest, end: (end - centre).squaredLength) else { return }
        let offset = start - centre
        let outer = radius + CollisionEpsilon.sphereRadius
        guard
            let fraction = Self.entry(
                halfway: direction.dot(offset), excess: offset.dot(offset) - outer * outer, length: length),
            fraction < result.fraction
        else { return }
        let point = start + fraction * (end - start)
        hit(at: point, fraction: fraction, normal: (point - centre) * (1 / outer))
    }

    /// Moves the volume's middle through an upright cylinder (`CM_TraceThroughVerticalCylinder`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - centre: The cylinder's middle.
    ///   - radius: The cylinder's radius, in world units.
    ///   - halfHeight: Half the cylinder's height, in world units.
    private mutating func traceThroughCylinder(at centre: Vector3, radius: Float, halfHeight: Float) {
        let (low, high) = (centre.z - halfHeight, centre.z + halfHeight)
        let (flatStart, flatEnd, flatCentre) = (start.flattened, end.flattened, centre.flattened)
        if start.z <= high, start.z >= low, (flatStart - flatCentre).squaredLength < radius * radius {
            return blockAtStart(isAllSolid: (flatEnd - flatCentre).squaredLength < radius * radius)
        }
        var direction = flatEnd - flatStart
        let length = direction.normalize()
        let nearest = flatCentre.squaredDistance(fromLineBetween: flatStart, and: flatEnd, direction: direction)
        guard !Self.misses(radius, nearest: nearest, end: (flatEnd - flatCentre).squaredLength) else { return }
        let offset = flatStart - flatCentre
        let outer = radius + CollisionEpsilon.sphereRadius
        guard
            let fraction = Self.entry(
                halfway: offset.dot(direction), excess: offset.dot(offset) - outer * outer, length: length),
            fraction < result.fraction
        else { return }
        let point = start + fraction * (end - start)
        guard point.z <= high, point.z >= low else { return }
        hit(at: point, fraction: fraction, normal: (point - centre).flattened * (1 / outer))
    }

    /// Notes that the way starts inside a round part.
    ///
    /// - Parameter isAllSolid: A Boolean value that indicates whether it ends there too.
    private mutating func blockAtStart(isAllSolid: Bool) {
        result.fraction = 0
        result.startsInSolid = true
        if isAllSolid { result.isAllSolid = true }
    }

    /// Notes a hit on a round part.
    ///
    /// - Parameters:
    ///   - point: Where the part is hit, relative to the model.
    ///   - fraction: The part of the way up to it.
    ///   - normal: The direction the part faces there.
    private mutating func hit(at point: Vector3, fraction: Float, normal: Vector3) {
        result.fraction = fraction
        result.plane = Plane(normal: normal, distance: normal.dot(modelOrigin + point))
        result.contents = .body
    }

    /// Returns whether a way can't hit a round part.
    ///
    /// - Parameters:
    ///   - radius: The part's radius, in world units.
    ///   - nearest: The square of the distance from the part's middle to the way.
    ///   - end: The square of the distance to the way's end.
    /// - Returns: `true` when the way stays outside and doesn't end just in front of the part.
    private static func misses(_ radius: Float, nearest: Float, end: Float) -> Bool {
        let limit = Double(radius) + CollisionEpsilon.surfaceClip
        return nearest >= radius * radius && Double(end) > limit * limit
    }

    /// Returns the part of a way up to a round part, as the smaller solution of a quadratic equation.
    ///
    /// - Parameters:
    ///   - halfway: The start's offset from the part's middle along the way. The equation has twice this.
    ///   - excess: The square of the start's distance from the middle, less the square of the radius.
    ///   - length: The way's length, in world units.
    /// - Returns: The fraction, at least 0, or `nil` when the way doesn't get there.
    private static func entry(halfway: Float, excess: Float, length: Float) -> Float? {
        let linear = 2 * halfway
        let discriminant = linear * linear - 4 * excess
        guard discriminant > 0 else { return nil }
        let distance = (-linear - discriminant.approximateSquareRoot) * 0.5
        return distance < 0 ? 0 : distance / length
    }
}

extension Vector3 {
    /// The square of the vector's length (`VectorLengthSquared`, `q_shared.h`).
    fileprivate var squaredLength: Float { dot(self) }

    /// The vector without its height.
    fileprivate var flattened: Vector3 { Vector3(x, y, 0) }

    /// Returns the square of the point's distance from a line between two points (`CM_DistanceFromLineSquared`,
    /// `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - start: The line's start.
    ///   - end: The line's end.
    ///   - direction: The direction from the start to the end, of unit length.
    /// - Returns: The square of the distance to the nearest point of the line, its ends included.
    fileprivate func squaredDistance(
        fromLineBetween start: Vector3, and end: Vector3, direction: Vector3
    ) -> Float {
        let nearest = start + direction * (self - start).dot(direction)
        for axis in 0..<3 {
            let (place, first, last) = (nearest[axis], start[axis], end[axis])
            // Beyond one of the ends, which is then the nearest point.
            guard (place > first && place > last) || (place < first && place < last) else { continue }
            return (self - (abs(place - first) < abs(place - last) ? start : end)).squaredLength
        }
        return (self - nearest).squaredLength
    }
}

extension Float {
    /// The number's square root, to within a few millionths (`SquareRootFloat`, `cm_trace.c`).
    ///
    /// The number must be positive. Results have to carry id's error, so the exact function is no substitute.
    fileprivate var approximateSquareRoot: Float {
        let half = self * 0.5
        var inverse = Float(bitPattern: UInt32(bitPattern: 0x5F37_59DF - (Int32(bitPattern: bitPattern) >> 1)))
        inverse *= 1.5 - half * inverse * inverse
        inverse *= 1.5 - half * inverse * inverse
        return self * inverse
    }
}
