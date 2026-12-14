// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// How a position or an angle changes over time (`trajectory_t`, `q_shared.h`).
///
/// The server sends the movement once and each client works out the value for its own clock, so a rocket in flight
/// costs nothing until it hits.
///
/// ```swift
/// var rocket = Trajectory()
/// rocket.base = muzzle
/// rocket.delta = direction * 900
/// ```
public struct Trajectory: Equatable, Sendable {
    /// The kind of movement (`trType`).
    ///
    /// The game and the client's own module give the numbers their meaning.
    public var kind: Int32 = 0

    /// The time the movement starts in milliseconds of the server's clock (`trTime`).
    public var time: Int32 = 0

    /// How long the movement lasts in milliseconds, or 0 when it has no end (`trDuration`).
    public var duration: Int32 = 0

    /// The value at the start (`trBase`).
    public var base = Vector3()

    /// The change, such as a speed in units per second (`trDelta`).
    public var delta = Vector3()

    /// Creates a trajectory that stays at zero.
    public init() {}
}
