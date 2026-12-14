// SPDX-License-Identifier: GPL-2.0-or-later

/// A box with sides along the coordinate axes, in world units.
///
/// id passes `mins` and `maxs` side by side. Entities, brushes and models carry one. To fit a box round
/// points, start with ``empty`` and ``insert(_:)`` each.
///
/// ```swift
/// let box = Bounds(containing: vertices)
/// ```
public struct Bounds: Equatable, Sendable {
    /// The corner with the smallest coordinates.
    public var minimum: Vector3

    /// The corner with the largest coordinates.
    public var maximum: Vector3

    /// The box that holds nothing, inside out so that the first point inserted sets both corners
    /// (`ClearBounds`, `q_math.c`).
    public static let empty = Bounds(
        minimum: Vector3(repeating: 99999), maximum: Vector3(repeating: -99999)
    )

    /// Creates a box from its corners.
    ///
    /// - Parameters:
    ///   - minimum: The corner with the smallest coordinates.
    ///   - maximum: The corner with the largest coordinates.
    public init(minimum: Vector3, maximum: Vector3) {
        self.minimum = minimum
        self.maximum = maximum
    }

    /// Creates the smallest box around points.
    ///
    /// - Parameter points: The points to hold. Without any, the box is ``empty``.
    public init(containing points: some Sequence<Vector3>) {
        self = .empty
        for point in points { insert(point) }
    }

    /// Grows the box to hold a point (`AddPointToBounds`, `q_math.c`).
    ///
    /// ```swift
    /// bounds.insert(vertex.position)
    /// ```
    ///
    /// - Parameter point: The point to hold.
    public mutating func insert(_ point: Vector3) {
        minimum.replace(with: point, where: point .< minimum)
        maximum.replace(with: point, where: point .> maximum)
    }

    /// The radius of the sphere about the origin that holds the box (`RadiusFromBounds`, `q_math.c`).
    public var radius: Float {
        let low = Vector3(abs(minimum.x), abs(minimum.y), abs(minimum.z))
        let high = Vector3(abs(maximum.x), abs(maximum.y), abs(maximum.z))
        return high.replacing(with: low, where: low .> high).length
    }
}
