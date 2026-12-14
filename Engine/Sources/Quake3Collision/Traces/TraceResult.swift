// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// How far something got and what stopped it (`trace_t`, `q_shared.h`).
///
/// ``CollisionMap/trace(_:using:)`` gives one. The number of the entity that was hit isn't here, because the map
/// doesn't know of entities.
///
/// ```swift
/// let result = map.trace(query, using: &workspace)
/// if let plane = result.plane, plane.normal.z > 0.7 { stand(on: plane) }
/// ```
public struct TraceResult: Equatable, Sendable {
    /// A Boolean value that indicates whether the whole way is inside something solid.
    public internal(set) var isAllSolid = false

    /// A Boolean value that indicates whether the start is inside something solid.
    public internal(set) var startsInSolid = false

    /// The part of the way that is free, from 0 to 1.
    public internal(set) var fraction: Float = 1

    /// Where the thing that moves ends up, in world units.
    public internal(set) var endPosition: Vector3

    /// The plane that was hit, or `nil` when nothing was hit or the start is inside something.
    ///
    /// For a moved model only its normal has been turned to the world. Its distance is the one that the model has in
    /// its own place, as for id.
    public internal(set) var plane: Plane?

    /// What the surface that was hit is like.
    public internal(set) var surfaceFlags: SurfaceFlags = []

    /// What fills the solid that was hit, or the one the start is in.
    public internal(set) var contents: ContentFlags = []

    /// Creates the result of a trace that nothing stops.
    ///
    /// - Parameter end: Where the trace ends.
    public init(reaching end: Vector3) { endPosition = end }

    /// Notes that something is inside a solid all the way.
    ///
    /// - Parameter contents: What fills the solid, or `nil` to leave ``contents`` as it is.
    mutating func block(by contents: ContentFlags?) {
        isAllSolid = true
        startsInSolid = true
        fraction = 0
        if let contents { self.contents = contents }
    }
}
