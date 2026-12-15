// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The bridge answers the native game module's questions about the map and moves its entities, with the same
/// world functions its bytecode system calls use (`sv_world.c`, through `sv_game.c`).
extension GameBridge: GameWorldServices {
    /// Keeps the native module's entity count as the place of its entities (`SV_LocateGameData`, `sv_game.c`).
    ///
    /// - Parameter count: The number of entities in use.
    func locateEntities(count: Int) {
        layout = GameStateLayout(entityCount: count)
    }

    /// Gives an entity the shape of a part of the map (`SV_SetBrushModel`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - name: The part's name: a star and its number.
    ///   - entity: The entity's handle.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the map has no such part or there is no map.
    func setMapModel<Game: GameState & ~Copyable>(
        _ name: String, of entity: GameEntityHandle, in game: inout Game
    ) throws(EngineError) {
        try withWorld { world throws in _ = try world.setMapModel(name, of: entity, in: &game) }
    }

    /// Puts an entity where it is now (`SV_LinkEntity`, `sv_world.c`).
    ///
    /// While a level loads, an entity that touches more than two areas is reported to developers, as id does.
    ///
    /// - Parameters:
    ///   - entity: The entity's handle.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the entity's number is impossible or there is no map.
    func link<Game: GameState & ~Copyable>(_ entity: GameEntityHandle, in game: inout Game) throws(EngineError) {
        let isCrowded = try withWorld { world throws in try world.link(entity, in: &game) }
        guard isCrowded, state == .loading else { return }
        let low = game.vector(.worldMinimums, at: entity)
        printDeveloper(
            "Object \(game.number(.number, at: entity)) touching 3 areas at "
                + "\(low.x.sixDecimals) \(low.y.sixDecimals) \(low.z.sixDecimals)\n")
    }

    /// Takes an entity out of the world (`SV_UnlinkEntity`, `sv_world.c`).
    ///
    /// - Parameters:
    ///   - entity: The entity's handle.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the entity's number is impossible or there is no map.
    func unlink<Game: GameState & ~Copyable>(_ entity: GameEntityHandle, in game: inout Game) throws(EngineError) {
        try withWorld { world throws in try world.unlink(entity, in: &game) }
    }

    /// Moves a box or a capsule through the map and its entities (`SV_Trace`, `sv_world.c`).
    ///
    /// - Parameters:
    ///   - query: The shape, its way and what stops it.
    ///   - passed: The entity that moves, or `ENTITYNUM_NONE`.
    ///   - game: The module.
    /// - Returns: What stops the shape first, and its entity.
    /// - Throws: `EngineError.drop` when an entity has a model the map doesn't, or there is no map.
    func trace<Game: GameState & ~Copyable>(
        _ query: TraceQuery, passing passed: Int32, in game: inout Game
    ) throws(EngineError) -> GameTrace {
        let layout = layout
        let hit = try withWorld { world throws in try world.trace(query, passing: passed, among: layout, in: game) }
        return GameTrace(hit.result, entity: hit.entity)
    }

    /// Returns what fills the place a point is in, entities included (`SV_PointContents`, `sv_world.c`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - passed: An entity that doesn't count.
    ///   - game: The module.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop` when an entity has a model the map doesn't, or there is no map.
    func contents<Game: GameState & ~Copyable>(
        at point: Vector3, passing passed: Int32, in game: inout Game
    ) throws(EngineError) -> ContentFlags {
        let layout = layout
        return try withWorld { world throws in try world.contents(at: point, passing: passed, among: layout, in: game) }
    }

    /// Returns whether one point can see another (`SV_inPVS` and `SV_inPVSIgnorePortals`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - target: The point to look at.
    ///   - viewer: The point to look from.
    ///   - ignoringPortals: `true` to leave out whether the areas are connected.
    /// - Returns: `true` when the map's visibility allows it.
    /// - Throws: `EngineError.drop` when there is no map.
    func canSee(_ target: Vector3, from viewer: Vector3, ignoringPortals: Bool) throws(EngineError) -> Bool {
        try withWorld { world in world.canSee(target, from: viewer, ignoringPortals: ignoringPortals) }
    }

    /// Opens or closes the portal of the areas an entity is in (`SV_AdjustAreaPortalState`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - entity: The entity's handle.
    ///   - isOpen: Whether the portal opens.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the entity's number is impossible or there is no map.
    func adjustPortal<Game: GameState & ~Copyable>(
        of entity: GameEntityHandle, isOpen: Bool, in game: inout Game
    ) throws(EngineError) {
        let index = try ServerWorld.index(of: entity, in: game)
        try withWorld { world throws in try world.adjustPortal(of: index, isOpen: isOpen) }
    }

    /// Returns whether two areas are connected through open portals (`CM_AreasConnected`, `cm_test.c`).
    ///
    /// - Parameters:
    ///   - first: An area's number.
    ///   - second: Another area's number.
    /// - Returns: `true` when they are.
    /// - Throws: `EngineError.drop` when there is no map.
    func areasConnected(_ first: Int, _ second: Int) throws(EngineError) -> Bool {
        try withWorld { world in world.areas.areConnected(first, second) }
    }

    /// Returns the entities whose boxes touch a box (`SV_AreaEntities`, `sv_world.c`).
    ///
    /// Each entity past the limit is reported on the console, as id reports it.
    ///
    /// - Parameters:
    ///   - box: The box, in world coordinates.
    ///   - limit: The most entities to list.
    ///   - game: The module.
    /// - Returns: The entities' numbers.
    /// - Throws: `EngineError.drop` when an entity's number is impossible, or there is no map.
    func entities<Game: GameState & ~Copyable>(
        in box: Bounds, limit: Int, in game: inout Game
    ) throws(EngineError) -> [Int] {
        let layout = layout
        let found = try withWorld { world throws in
            try world.entities(in: box, limit: max(limit, 0), among: layout, in: game)
        }
        for _ in 0..<found.overflowCount { print("SV_AreaEntities: MAXCOUNT\n") }
        return found.numbers
    }

    /// Returns whether a box touches an entity (`SV_EntityContact`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - box: The box, in world coordinates.
    ///   - entity: The entity's handle.
    ///   - shape: Whether the entity is taken as a box or a capsule.
    ///   - game: The module.
    /// - Returns: `true` when they overlap.
    /// - Throws: `EngineError.drop` when the entity has a model the map doesn't, or there is no map.
    func touches<Game: GameState & ~Copyable>(
        _ box: Bounds, entity: GameEntityHandle, shape: TraceQuery.Shape, in game: inout Game
    ) throws(EngineError) -> Bool {
        try withWorld { world throws in try world.touches(box, entity: entity, shape: shape, in: game) }
    }

    /// Runs work on the world, which is taken out while it runs so that changing it doesn't copy it.
    ///
    /// - Parameter body: The work, which gets the world.
    /// - Returns: What the work returns.
    /// - Throws: `EngineError.drop` when there is no map, and the work's error as an `EngineError`: a fault of a
    ///   module's memory becomes a drop.
    private func withWorld<Answer>(_ body: (inout ServerWorld) throws -> Answer) throws(EngineError) -> Answer {
        guard var world = world.take() else { throw .drop("The server has no map") }
        let result = Swift.Result { try body(&world) }
        self.world = consume world
        do {
            return try result.get()
        } catch let error as EngineError {
            throw error
        } catch let error as VMError.Reason {
            if case .host(let engineError) = error { throw engineError }
            throw .drop("\(error)")
        } catch {
            throw .drop("\(error)")
        }
    }
}
