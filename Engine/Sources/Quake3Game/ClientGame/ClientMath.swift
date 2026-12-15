// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The rest of `q_math.c` the native `cgame` module uses, done in single precision as the bytecode does it.
///
/// ``GameMath`` has what the game module shares; these are the functions only the `cgame` calls.
///
/// ```swift
/// let axis = ClientMath.axis(of: Vector3(0, 90, 0))
/// let turn = ClientMath.angleSubtract(350, 10)  // -20
/// ```
enum ClientMath {
    /// Returns the axis of an object turned by angles: forward, left and up (`AnglesToAxis`, `q_math.c`).
    ///
    /// - Parameter angles: The pitch, yaw and roll in degrees.
    /// - Returns: The axis.
    static func axis(of angles: Vector3) -> Axis {
        let vectors = GameMath.directions(of: angles)
        return Axis(forward: vectors.forward, left: Vector3.zero - vectors.right, up: vectors.up)
    }

    /// Returns the difference of two angles, between -180 and 180 degrees (`AngleSubtract`, `q_math.c`).
    ///
    /// - Parameters:
    ///   - first: The angle subtracted from, in degrees.
    ///   - second: The angle subtracted, in degrees.
    /// - Returns: The difference.
    static func angleSubtract(_ first: Float, _ second: Float) -> Float {
        var angle = first - second
        while angle > 180 { angle -= 360 }
        while angle < -180 { angle += 360 }
        return angle
    }

    /// Returns the differences of three pairs of angles (`AnglesSubtract`, `q_math.c`).
    ///
    /// - Parameters:
    ///   - first: The angles subtracted from.
    ///   - second: The angles subtracted.
    /// - Returns: The differences, each between -180 and 180.
    static func anglesSubtract(_ first: Vector3, _ second: Vector3) -> Vector3 {
        Vector3(angleSubtract(first.x, second.x), angleSubtract(first.y, second.y), angleSubtract(first.z, second.z))
    }

    /// Returns an angle between 0 and 360 degrees, rounded to a 16-bit fraction of a turn (`AngleMod`).
    ///
    /// - Parameter angle: The angle in degrees.
    /// - Returns: The angle.
    static func angleMod(_ angle: Float) -> Float { GameMath.normalized360(angle) }

    /// Returns the angle a fraction of the short way from one angle to another (`LerpAngle`, `q_math.c`).
    ///
    /// - Parameters:
    ///   - from: The angle at 0, in degrees.
    ///   - to: The angle at 1, in degrees.
    ///   - fraction: How far, from 0 to 1.
    /// - Returns: The angle, not normalised.
    static func lerpAngle(from: Float, to: Float, fraction: Float) -> Float {
        var target = to
        if target - from > 180 { target -= 360 }
        if target - from < -180 { target += 360 }
        return from + fraction * (target - from)
    }

    /// Returns `vector + scale * direction`, component by component (`VectorMA`, `q_shared.h`).
    ///
    /// - Parameters:
    ///   - vector: The start.
    ///   - scale: The factor.
    ///   - direction: The direction.
    /// - Returns: The sum.
    static func multiplyAdd(_ vector: Vector3, _ scale: Float, _ direction: Vector3) -> Vector3 {
        Vector3(vector.x + direction.x * scale, vector.y + direction.y * scale, vector.z + direction.z * scale)
    }

    /// Returns a vector perpendicular to a unit vector (`PerpendicularVector`, `q_math.c`).
    ///
    /// The axis the vector points along least is projected onto the plane the vector is normal to, then made a
    /// unit vector.
    ///
    /// - Parameter source: A unit vector.
    /// - Returns: A unit vector at right angles to it.
    static func perpendicular(to source: Vector3) -> Vector3 {
        var position = 0
        var minimum: Float = 1
        for axis in 0..<3 where abs(source[axis]) < minimum {
            position = axis
            minimum = abs(source[axis])
        }
        var temporary = Vector3.zero
        temporary[position] = 1
        var result = projectPointOnPlane(temporary, normal: source)
        result.normalize()
        return result
    }

    /// Returns a point projected onto the plane through the origin with a normal (`ProjectPointOnPlane`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - normal: The plane's normal; it need not be a unit vector.
    /// - Returns: The projected point.
    static func projectPointOnPlane(_ point: Vector3, normal: Vector3) -> Vector3 {
        let inverse = 1 / normal.dot(normal)
        let distance = normal.dot(point) * inverse
        let scaled = Vector3(normal.x * inverse, normal.y * inverse, normal.z * inverse)
        return Vector3(point.x - distance * scaled.x, point.y - distance * scaled.y, point.z - distance * scaled.z)
    }

    /// Returns a point turned about a direction by an angle (`RotatePointAroundVector`, `q_math.c`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - direction: The axis to turn about, a unit vector.
    ///   - degrees: The angle in degrees.
    /// - Returns: The turned point.
    static func rotate(_ point: Vector3, around direction: Vector3, degrees: Float) -> Vector3 {
        let forward = direction
        let right = perpendicular(to: forward)
        let up = right.cross(forward)
        let matrix = [right, up, forward]
        // `im` is the transpose of `m`: its rows are the three vectors themselves.
        let inverse = [right, up, forward]
        // `DEG2RAD` is `( a * M_PI ) / 180.0F`: two single-precision steps, not one folded constant.
        let radians = degrees * Float(Double.pi) / 180
        let cosine = GameMath.cosine(radians)
        let sine = GameMath.sine(radians)
        let zRotation = [Vector3(cosine, sine, 0), Vector3(-sine, cosine, 0), Vector3(0, 0, 1)]
        let temporary = multiply(matrixRows(matrix), zRotation)
        let rotation = multiply(temporary, inverse)
        return Vector3(
            rotation[0].x * point.x + rotation[0].y * point.y + rotation[0].z * point.z,
            rotation[1].x * point.x + rotation[1].y * point.y + rotation[1].z * point.z,
            rotation[2].x * point.x + rotation[2].y * point.y + rotation[2].z * point.z)
    }

    /// Returns the matrix `m` of `RotatePointAroundVector`, whose columns are the three vectors.
    ///
    /// - Parameter vectors: The right, up and forward vectors.
    /// - Returns: The rows.
    private static func matrixRows(_ vectors: [Vector3]) -> [Vector3] {
        [
            Vector3(vectors[0].x, vectors[1].x, vectors[2].x), Vector3(vectors[0].y, vectors[1].y, vectors[2].y),
            Vector3(vectors[0].z, vectors[1].z, vectors[2].z),
        ]
    }

    /// Returns the product of two 3 × 3 matrices given as rows (`MatrixMultiply`, `q_math.c`).
    ///
    /// - Parameters:
    ///   - first: The left matrix's rows.
    ///   - second: The right matrix's rows.
    /// - Returns: The product's rows.
    static func multiply(_ first: [Vector3], _ second: [Vector3]) -> [Vector3] {
        first.map { row in
            Vector3(
                row.x * second[0].x + row.y * second[1].x + row.z * second[2].x,
                row.x * second[0].y + row.y * second[1].y + row.z * second[2].y,
                row.x * second[0].z + row.y * second[1].z + row.z * second[2].z)
        }
    }

    /// Returns the product of two axes taken as matrices whose rows are forward, left and up
    /// (`MatrixMultiply`, `q_math.c`).
    ///
    /// ```swift
    /// let axis = ClientMath.multiply(tag.axis, parent.axis)
    /// ```
    ///
    /// - Parameters:
    ///   - first: The left matrix.
    ///   - second: The right matrix.
    /// - Returns: The product.
    static func multiply(_ first: Axis, _ second: Axis) -> Axis {
        let rows = multiply(
            [first.forward, first.left, first.up], [second.forward, second.left, second.up])
        return Axis(forward: rows[0], left: rows[1], up: rows[2])
    }

    /// Returns one of an axis's vectors by its number, 0 for forward, 1 for left and 2 for up (`axis[i]`).
    ///
    /// - Parameters:
    ///   - axis: The axis.
    ///   - index: The vector's number, from 0 to 2.
    /// - Returns: The vector.
    static func row(_ axis: Axis, _ index: Int) -> Vector3 {
        switch index {
        case 0: axis.forward
        case 1: axis.left
        default: axis.up
        }
    }

    /// Returns an axis with each of its vectors scaled (`VectorScale` on each of `axis[0]` to `axis[2]`).
    ///
    /// - Parameters:
    ///   - axis: The axis.
    ///   - scale: The factor.
    /// - Returns: The scaled axis.
    static func scaled(_ axis: Axis, by scale: Float) -> Axis {
        Axis(forward: axis.forward * scale, left: axis.left * scale, up: axis.up * scale)
    }
}
