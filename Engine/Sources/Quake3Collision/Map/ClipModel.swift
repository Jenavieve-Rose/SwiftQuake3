// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// What a trace or a question about contents is about (`clipHandle_t`, `cm_load.c`).
///
/// id uses numbers, and keeps one box that every caller overwrites (`CM_TempBoxModel`). Here the box is part of
/// the value, so traces against different boxes can't disturb each other.
///
/// ```swift
/// let door = try map.model(at: 3)
/// let player = ClipModel.box(playerBounds)
/// ```
public enum ClipModel: Equatable, Sendable {
    /// The whole map.
    case world

    /// A part of the map that moves, which ``CollisionMap/model(at:)`` gives.
    case submodel(Submodel)

    /// A box, which counts as a body.
    case box(Bounds)

    /// An upright capsule that fills a box's height, which counts as a body.
    ///
    /// Its radius is half the box's size along x, or half its height when that is less.
    case capsule(Bounds)

    /// The name of a part of a map that moves.
    ///
    /// Only ``CollisionMap/model(at:)`` makes one, after it has checked that the part exists. Use it with the same
    /// map.
    ///
    /// ```swift
    /// if case .submodel(let part) = try map.model(at: 3) { remember(part) }
    /// ```
    public struct Submodel: Equatable, Sendable {
        /// The part's index in the map, at least 1.
        let index: Int
    }
}

/// Where a model is when it isn't where the map has it.
///
/// ``TraceQuery/placement`` takes one for a door that has moved or a player.
///
/// ```swift
/// let placement = ModelPlacement(origin: door.origin, angles: door.angles)
/// ```
public struct ModelPlacement: Equatable, Sendable {
    /// How far the model is from its place in the map, in world units.
    public var origin: Vector3

    /// How the model is turned about ``origin``.
    ///
    /// Boxes ignore it.
    public var angles: Angles

    /// Creates a placement.
    ///
    /// - Parameters:
    ///   - origin: How far the model is from its place in the map, in world units.
    ///   - angles: How the model is turned.
    public init(origin: Vector3, angles: Angles = Angles(pitch: 0, yaw: 0, roll: 0)) {
        self.origin = origin
        self.angles = angles
    }

    /// Returns the matrix that turns world directions into the model's, or `nil` when it isn't turned
    /// (`CreateRotationMatrix`, `cm_trace.c`).
    ///
    /// - Parameter model: The model.
    /// - Returns: The matrix.
    func rotation(of model: ClipModel) -> Axis? {
        // Boxes always stay upright.
        if case .box = model { return nil }
        guard angles.pitch != 0 || angles.yaw != 0 || angles.roll != 0 else { return nil }
        let (forward, right, up) = angles.vectors
        return Axis(forward: forward, left: right.negated, up: up)
    }
}
