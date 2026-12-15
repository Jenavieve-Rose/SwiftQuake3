// SPDX-License-Identifier: GPL-2.0-or-later

/// A plane that divides the world, ready for fast tests against boxes (`cplane_t`, `q_shared.h`).
///
/// The points on it satisfy `point.dot(normal) == distance`. Creating one works out ``kind`` and ``signBits``,
/// which ``sides(of:)`` uses to pick the corners of a box that matter.
///
/// ```swift
/// let floor = Plane(normal: Vector3(0, 0, 1), distance: 64)
/// floor.sides(of: box).contains(.front)
/// ```
public struct Plane: Equatable, Sendable {
    /// Whether a plane's normal is a coordinate axis (`PLANE_X` and the rest, `q_shared.h`).
    public enum Kind: UInt8, Sendable {
        /// The normal is (1, 0, 0).
        case x

        /// The normal is (0, 1, 0).
        case y

        /// The normal is (0, 0, 1).
        case z

        /// The normal is any other direction, negative axes included.
        case nonAxial
    }

    /// The sides of a plane that a box reaches.
    ///
    /// The raw values are those `BoxOnPlaneSide` returns. A box across the plane has both.
    public struct Sides: OptionSet, Sendable {
        /// The bits id returns: 1 for the front, 2 for the back.
        public let rawValue: UInt8

        /// Creates a set from id's bits.
        ///
        /// - Parameter rawValue: 1 for the front, 2 for the back, 3 for both.
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        /// The side the normal points to.
        public static let front = Sides(rawValue: 1)

        /// The side the normal points away from.
        public static let back = Sides(rawValue: 2)
    }

    /// The direction of the plane's front, of unit length.
    public let normal: Vector3

    /// The distance from the origin to the plane along ``normal``, in world units.
    public let distance: Float

    /// Whether the plane is axial, for faster tests (`PlaneTypeForNormal`, `q_shared.h`).
    public let kind: Kind

    /// The signs of the normal's components: bit 0 is set when x is negative, bit 1 for y and bit 2 for z
    /// (`SetPlaneSignbits`, `q_math.c`).
    public let signBits: UInt8

    /// Creates a plane.
    ///
    /// - Parameters:
    ///   - normal: The direction of the front, of unit length.
    ///   - distance: The distance from the origin along the normal, in world units.
    public init(normal: Vector3, distance: Float) {
        self.normal = normal
        self.distance = distance
        kind = normal.x == 1 ? .x : normal.y == 1 ? .y : normal.z == 1 ? .z : .nonAxial
        signBits = (normal.x < 0 ? 1 : 0) | (normal.y < 0 ? 2 : 0) | (normal.z < 0 ? 4 : 0)
    }

    /// Creates a plane that tests boxes as a slanted one whatever its normal.
    ///
    /// id's view frustum marks its four planes `PLANE_NON_AXIAL` (`R_SetupFrustum`, `tr_main.c`), so a box is
    /// measured against them by its corners even when a normal lies along an axis.
    ///
    /// ```swift
    /// let side = Plane(slantedNormal: normal, distance: origin.dot(normal))
    /// ```
    ///
    /// - Parameters:
    ///   - normal: The direction of the front, of unit length.
    ///   - distance: The distance from the origin along the normal, in world units.
    public init(slantedNormal normal: Vector3, distance: Float) {
        self.normal = normal
        self.distance = distance
        kind = .nonAxial
        signBits = (normal.x < 0 ? 1 : 0) | (normal.y < 0 ? 2 : 0) | (normal.z < 0 ? 4 : 0)
    }

    /// Creates the plane through three points (`PlaneFromPoints`, `q_math.c`).
    ///
    /// The front is the side from which the points run clockwise. The result is `nil` when the points lie on one
    /// line.
    ///
    /// - Parameters:
    ///   - first: The first point.
    ///   - second: The second point.
    ///   - third: The third point.
    public init?(through first: Vector3, _ second: Vector3, _ third: Vector3) {
        var normal = (third - first).cross(second - first)
        if normal.normalize() == 0 { return nil }
        self.init(normal: normal, distance: first.dot(normal))
    }

    /// Returns the sides of the plane that a box reaches (`BoxOnPlaneSide`, `q_math.c`).
    ///
    /// ```swift
    /// if plane.sides(of: entityBounds) == .back { return }  // out of view
    /// ```
    ///
    /// - Parameter box: The box to test.
    /// - Returns: The front, the back or both.
    public func sides(of box: Bounds) -> Sides {
        if kind != .nonAxial {
            let axis = Int(kind.rawValue)
            if distance <= box.minimum[axis] { return .front }
            if distance >= box.maximum[axis] { return .back }
            return [.front, .back]
        }
        // The corners farthest along the normal and farthest against it.
        let isNegative = normal .< 0
        let nearest = box.maximum.replacing(with: box.minimum, where: isNegative)
        let farthest = box.minimum.replacing(with: box.maximum, where: isNegative)
        var sides: Sides = []
        if normal.dot(nearest) >= distance { sides.insert(.front) }
        if normal.dot(farthest) < distance { sides.insert(.back) }
        return sides
    }
}
