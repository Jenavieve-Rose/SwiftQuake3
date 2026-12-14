// SPDX-License-Identifier: GPL-2.0-or-later

/// A point, direction or size in the game's world, in world units.
///
/// X points east, y north and z up. Arithmetic operators work on each component. The functions here keep the
/// order of operations of `q_math.c`, because reordering a sum changes its last bit and the port's results
/// have to match id's exactly; don't replace them with `sum()` or a fused multiply-add.
///
/// ```swift
/// let end = origin + forward * 8192
/// ```
public typealias Vector3 = SIMD3<Float>

extension Vector3 {
    /// Returns the dot product of two vectors (`DotProduct`, `q_shared.h`).
    ///
    /// ```swift
    /// let height = point.dot(plane.normal) - plane.distance
    /// ```
    ///
    /// - Parameter other: The second vector.
    /// - Returns: The sum of the products, taken in x, y, z order.
    public func dot(_ other: Vector3) -> Float {
        x * other.x + y * other.y + z * other.z
    }

    /// Returns the cross product of two vectors (`CrossProduct`, `q_shared.h`).
    ///
    /// ```swift
    /// Vector3(1, 0, 0).cross(Vector3(0, 1, 0))  // (0, 0, 1)
    /// ```
    ///
    /// - Parameter other: The second vector.
    /// - Returns: The vector perpendicular to both, by the right-hand rule.
    public func cross(_ other: Vector3) -> Vector3 {
        Vector3(
            y * other.z - z * other.y,
            z * other.x - x * other.z,
            x * other.y - y * other.x
        )
    }

    /// The vector's length (`VectorLength`, `q_shared.h`).
    public var length: Float { dot(self).squareRoot() }

    /// Returns the distance between two points (`Distance`, `q_shared.h`).
    ///
    /// ```swift
    /// let range = eye.distance(to: target)
    /// ```
    ///
    /// - Parameter other: The other point.
    /// - Returns: The distance in world units.
    public func distance(to other: Vector3) -> Float { (other - self).length }

    /// Scales the vector to unit length and returns the length it had (`VectorNormalize`, `q_math.c`).
    ///
    /// A zero vector stays zero.
    ///
    /// ```swift
    /// var direction = target - eye
    /// let range = direction.normalize()
    /// ```
    ///
    /// - Returns: The length before the change.
    @discardableResult
    public mutating func normalize() -> Float {
        let length = self.length
        if length != 0 { self *= 1 / length }
        return length
    }

    /// The vector scaled to unit length, or zero for a zero vector (`VectorNormalize2`, `q_math.c`).
    public var normalized: Vector3 {
        var result = self
        result.normalize()
        return result
    }

    /// The vector scaled to about unit length with ``Swift/Float/approximateReciprocalSquareRoot``
    /// (`VectorNormalizeFast`, `q_shared.h`).
    ///
    /// The vector must not be zero.
    public var approximatelyNormalized: Vector3 { self * dot(self).approximateReciprocalSquareRoot }

    /// Returns the point moved onto a plane through the origin (`ProjectPointOnPlane`, `q_math.c`).
    ///
    /// ```swift
    /// let along = velocity.projected(ontoPlaneWithNormal: ground.normal)
    /// ```
    ///
    /// - Parameter normal: The plane's normal, which must not be zero. It need not have unit length, but id's
    ///   formula is exact only if it has.
    /// - Returns: The nearest point of the plane.
    public func projected(ontoPlaneWithNormal normal: Vector3) -> Vector3 {
        let inverse = 1 / normal.dot(normal)
        let distance = normal.dot(self) * inverse
        return self - distance * (normal * inverse)
    }

    /// A unit vector perpendicular to this one, which must have unit length (`PerpendicularVector`, `q_math.c`).
    ///
    /// It is the coordinate axis least in line with the vector, projected onto the plane the vector is normal to.
    public var perpendicular: Vector3 {
        var axis = 0
        var smallest: Float = 1
        for index in 0..<3 where abs(self[index]) < smallest {
            axis = index
            smallest = abs(self[index])
        }
        var candidate = Vector3.zero
        candidate[axis] = 1
        return candidate.projected(ontoPlaneWithNormal: self).normalized
    }

    /// Two unit vectors perpendicular to this one, which must have unit length, and to each other
    /// (`MakeNormalVectors`, `q_math.c`).
    public var perpendicularPair: (right: Vector3, up: Vector3) {
        // Turning and negating the components can't give a vector in line with the original.
        var right = Vector3(z, -x, y)
        right += self * -right.dot(self)
        right.normalize()
        return (right, right.cross(self))
    }

    /// Returns the point turned about an axis through the origin (`RotatePointAroundVector`, `q_math.c`).
    ///
    /// ```swift
    /// let turned = offset.rotated(about: Vector3(0, 0, 1), degrees: 90)
    /// ```
    ///
    /// - Parameters:
    ///   - direction: The axis to turn about, of unit length.
    ///   - degrees: The angle to turn by.
    /// - Returns: The turned point.
    public func rotated(about direction: Vector3, degrees: Float) -> Vector3 {
        let right = direction.perpendicular
        let toLocal = Axis(forward: right, left: right.cross(direction), up: direction)
        let radians = Float(Double(degrees) * Double.pi / 180)
        let (sine, cosine) = QuakeAngle.sineAndCosine(radians: radians)
        let turn = Axis(
            forward: Vector3(cosine, sine, 0), left: Vector3(-sine, cosine, 0), up: Vector3(0, 0, 1)
        )
        return toLocal.transposed.multiplied(by: turn).multiplied(by: toLocal).components(of: self)
    }
}

extension Float {
    /// One over the number's square root, to within about 0.2 per cent (`Q_rsqrt`, `q_math.c`).
    ///
    /// The number must be positive. Results have to carry id's error, so the exact function is no substitute.
    public var approximateReciprocalSquareRoot: Float {
        let half = self * 0.5
        // Halving the bit pattern halves the exponent, and the constant corrects for its bias.
        let guess = Float(bitPattern: UInt32(bitPattern: 0x5F37_59DF - (Int32(bitPattern: bitPattern) >> 1)))
        return guess * (1.5 - half * guess * guess)
    }
}
