// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Collision
public import Quake3Foundation

/// A type that answers the two questions movement asks of the world: where a moving box stops, and what is at a
/// point.
///
/// They are `pmove_t`'s `trace` and `pointcontents` (`bg_public.h`). The server answers with the map and the entities near the player, a client with what its snapshots hold. A
/// world may keep scratch space for its traces, so it can't be copied and is passed `inout`.
///
/// ```swift
/// var mover = PlayerMove(player: player, command: command)
/// mover.run(in: &world)
/// ```
public protocol MovementWorld: ~Copyable {
    /// Returns where a box moving from `start` to `end` stops, and what stopped it.
    ///
    /// - Parameters:
    ///   - start: The box's origin before the move.
    ///   - end: The box's origin after the move if nothing is in the way.
    ///   - box: The box around its origin.
    ///   - skipping: The number of the entity that moves, which never stops itself.
    ///   - mask: What stops the box.
    /// - Returns: The trace, with the number of the entity hit.
    mutating func trace(from start: Vector3, to end: Vector3, box: Bounds, skipping: Int32, mask: ContentFlags)
        -> GameTrace

    /// Returns what is at `point`.
    ///
    /// - Parameters:
    ///   - point: The place to look at.
    ///   - skipping: The number of the entity asking, whose own contents don't count.
    /// - Returns: The contents of the map and of any entity there.
    mutating func contents(at point: Vector3, skipping: Int32) -> ContentFlags
}

/// Where a moving box stopped in the game's world, and the entity that stopped it (`trace_t`, `q_shared.h`).
///
/// A ``MovementWorld`` makes one from the map's trace and its entities'.
///
/// ```swift
/// let trace = GameTrace(TraceResult(reaching: end), entity: GameRules.noEntity)
/// if trace.result.fraction < 1 { velocity = .zero }
/// ```
public struct GameTrace: Equatable, Sendable {
    /// The trace through the map or an entity's model.
    public var result: TraceResult

    /// The number of the entity hit: ``GameRules/worldEntity`` for the map, ``GameRules/noEntity`` for none.
    public var entityNumber: Int32

    /// Creates a trace from a collision trace and the entity it hit.
    ///
    /// - Parameters:
    ///   - result: The trace.
    ///   - entity: The number of the entity hit, or ``GameRules/noEntity``.
    public init(_ result: TraceResult, entity: Int32) {
        self.result = result
        entityNumber = entity
    }

    /// The normal of the plane hit, or zero when nothing was hit, as id's zeroed `trace_t` gives.
    public var normal: Vector3 { result.plane?.normal ?? .zero }
}
