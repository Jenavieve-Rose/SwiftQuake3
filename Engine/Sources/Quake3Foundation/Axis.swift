// SPDX-License-Identifier: GPL-2.0-or-later

/// An orientation as three perpendicular unit vectors, the rows of a 3 by 3 matrix.
///
/// id writes it `vec3_t axis[3]`. Entities, models and the view carry one, because moving a point with it
/// takes no trigonometry. Note the second row: an axis has *left*, where ``Angles/vectors`` has right.
///
/// ```swift
/// let axis = Axis(Angles(pitch: 0, yaw: 90, roll: 0))
/// let local = axis.components(of: point - origin)
/// ```
public struct Axis: Equatable, Sendable {
    /// The first row: the direction the object faces.
    public var forward: Vector3

    /// The second row: the direction to the object's left.
    public var left: Vector3

    /// The third row: the direction above the object.
    public var up: Vector3

    /// The orientation of an object that is not turned (`axisDefault`, `q_math.c`).
    public static let identity = Axis(
        forward: Vector3(1, 0, 0), left: Vector3(0, 1, 0), up: Vector3(0, 0, 1)
    )

    /// Creates an axis from its rows.
    ///
    /// - Parameters:
    ///   - forward: The direction the object faces.
    ///   - left: The direction to its left.
    ///   - up: The direction above it.
    public init(forward: Vector3, left: Vector3, up: Vector3) {
        self.forward = forward
        self.left = left
        self.up = up
    }

    /// Creates the axis of an object turned by angles (`AnglesToAxis`, `q_math.c`).
    ///
    /// - Parameter angles: The object's angles.
    public init(_ angles: Angles) {
        let vectors = angles.vectors
        self.init(forward: vectors.forward, left: Vector3.zero - vectors.right, up: vectors.up)
    }

    /// The axis with rows and columns exchanged, which turns the opposite way.
    public var transposed: Axis {
        Axis(
            forward: Vector3(forward.x, left.x, up.x),
            left: Vector3(forward.y, left.y, up.y),
            up: Vector3(forward.z, left.z, up.z)
        )
    }

    /// Returns a vector's components along the three rows (`VectorRotate`, `q_math.c`).
    ///
    /// ```swift
    /// Axis.identity.components(of: point)  // point
    /// ```
    ///
    /// - Parameter vector: A vector in world coordinates.
    /// - Returns: How far it reaches forward, left and up.
    public func components(of vector: Vector3) -> Vector3 {
        Vector3(forward.dot(vector), left.dot(vector), up.dot(vector))
    }

    /// Returns the matrix product of two axes (`MatrixMultiply`, `q_math.c`).
    ///
    /// ```swift
    /// let world = tagAxis.multiplied(by: parentAxis)
    /// ```
    ///
    /// - Parameter other: The second matrix: the parent's orientation, when this one is relative to it.
    /// - Returns: The combined orientation.
    public func multiplied(by other: Axis) -> Axis {
        Axis(forward: other.blend(forward), left: other.blend(left), up: other.blend(up))
    }

    /// Returns the sum of the rows, each scaled by one component.
    ///
    /// - Parameter weights: The scales of ``forward``, ``left`` and ``up``.
    /// - Returns: The vector with those components.
    private func blend(_ weights: Vector3) -> Vector3 {
        weights.x * forward + weights.y * left + weights.z * up
    }
}
