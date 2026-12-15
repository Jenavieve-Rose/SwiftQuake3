// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation

/// The world a native player moves through: the server's traces and contents, with the module's entities
/// (`pm.trace = trap_Trace` and `pm.pointcontents = trap_PointContents`, `g_active.c`).
///
/// Movement can't throw, but the server's traces can, so the world keeps the first error and goes on with an
/// empty trace; ``NativeGame/move(_:)`` rethrows it once the move is over. The world holds the module while the
/// player moves, because the server reads the module's entities to trace against them.
///
/// ```swift
/// var world = NativeMovementWorld(game: game)
/// move.run(in: &world)
/// game = world.game
/// if let error = world.error { throw error }
/// ```
struct NativeMovementWorld: MovementWorld, ~Copyable {
    /// The module, which the server reads for its entities.
    var game: NativeGame

    /// The first error a trace or a contents query threw, or `nil` if none did.
    var error: EngineError?

    /// Creates a world from the module that moves a player through it.
    ///
    /// - Parameter game: The module.
    init(game: consuming NativeGame) {
        self.game = game
    }

    mutating func trace(
        from start: Vector3, to end: Vector3, box: Bounds, skipping: Int32, mask: ContentFlags
    ) -> GameTrace {
        let services = game.services
        let query = TraceQuery(start: start, end: end, box: box, mask: mask)
        do {
            return try services.trace(query, passing: skipping, in: &game)
        } catch {
            self.error = self.error ?? error
            return GameTrace(TraceResult(reaching: end), entity: GameRules.noEntity)
        }
    }

    mutating func contents(at point: Vector3, skipping: Int32) -> ContentFlags {
        let services = game.services
        do {
            return try services.contents(at: point, passing: skipping, in: &game)
        } catch {
            self.error = self.error ?? error
            return []
        }
    }
}

extension NativeGame {
    /// Moves a player through its command against the world (`Pmove`, run as `ClientThink_real` runs it).
    ///
    /// - Parameter move: The move, whose player state comes out moved, with what it touched.
    /// - Throws: `EngineError` when one of the move's traces failed.
    mutating func move(_ move: inout PlayerMove) throws(EngineError) {
        var world = NativeMovementWorld(game: consume self)
        move.run(in: &world)
        self = world.game
        if let error = world.error { throw error }
    }
}
