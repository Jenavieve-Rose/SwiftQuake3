// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Collision
public import Quake3Foundation

/// A type that answers the game module's questions about the map and moves its entities in it: the part of the
/// module's imports (`gameImport_t`, `g_public.h`) that the server's world (`sv_world.c`) carries out.
///
/// ``GameServices`` refines it with the rest. The server's bridge conforms; it takes its world out for each call,
/// so each call fails when there is no map. An entity is named by its handle in the module
/// (``GameState/entity(_:in:)``): an address for bytecode, a number for the native module.
///
/// ```swift
/// try services.link(game.entity(3, in: layout), in: &game)
/// let hit = try services.trace(query, passing: 3, in: &game)
/// ```
public protocol GameWorldServices: AnyObject {
    /// Tells the server how many entities the native module uses, from entity 0 (`trap_LocateGameData`).
    ///
    /// A bytecode module also says where its entities and players are; the native module's are Swift values, so
    /// only the count matters.
    ///
    /// - Parameter count: The number of entities in use, `num_entities`.
    func locateEntities(count: Int)

    /// Gives an entity the shape of a part of the map (`trap_SetBrushModel`).
    ///
    /// - Parameters:
    ///   - name: The part's name: a star and its number.
    ///   - entity: The entity's handle.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the map has no such part or there is no map.
    func setMapModel<Game: GameState & ~Copyable>(
        _ name: String, of entity: GameEntityHandle, in game: inout Game
    ) throws(EngineError)

    /// Puts an entity where it is now (`trap_LinkEntity`).
    ///
    /// - Parameters:
    ///   - entity: The entity's handle.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the entity's number is impossible or there is no map.
    func link<Game: GameState & ~Copyable>(_ entity: GameEntityHandle, in game: inout Game) throws(EngineError)

    /// Takes an entity out of the world (`trap_UnlinkEntity`).
    ///
    /// - Parameters:
    ///   - entity: The entity's handle.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the entity's number is impossible or there is no map.
    func unlink<Game: GameState & ~Copyable>(_ entity: GameEntityHandle, in game: inout Game) throws(EngineError)

    /// Moves a box or a capsule through the map and its entities (`trap_Trace` and `trap_TraceCapsule`).
    ///
    /// - Parameters:
    ///   - query: The shape, its way and what stops it.
    ///   - passed: The entity that moves, which isn't in its own way, or `ENTITYNUM_NONE`.
    ///   - game: The module.
    /// - Returns: What stops the shape first, and its entity.
    /// - Throws: `EngineError.drop` when an entity has a model the map doesn't, or there is no map.
    func trace<Game: GameState & ~Copyable>(
        _ query: TraceQuery, passing passed: Int32, in game: inout Game
    ) throws(EngineError) -> GameTrace

    /// Returns what fills the place a point is in, entities included (`trap_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - passed: An entity that doesn't count.
    ///   - game: The module.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop` when an entity has a model the map doesn't, or there is no map.
    func contents<Game: GameState & ~Copyable>(
        at point: Vector3, passing passed: Int32, in game: inout Game
    ) throws(EngineError) -> ContentFlags

    /// Returns whether one point can see another (`trap_InPVS` and `trap_InPVSIgnorePortals`).
    ///
    /// - Parameters:
    ///   - target: The point to look at.
    ///   - viewer: The point to look from.
    ///   - ignoringPortals: `true` to leave out whether the areas are connected.
    /// - Returns: `true` when the map's visibility allows it.
    /// - Throws: `EngineError.drop` when there is no map.
    func canSee(_ target: Vector3, from viewer: Vector3, ignoringPortals: Bool) throws(EngineError) -> Bool

    /// Opens or closes the portal of the areas an entity is in (`trap_AdjustAreaPortalState`).
    ///
    /// - Parameters:
    ///   - entity: The entity's handle.
    ///   - isOpen: Whether the portal opens.
    ///   - game: The module.
    /// - Throws: `EngineError.drop` when the entity's number is impossible or there is no map.
    func adjustPortal<Game: GameState & ~Copyable>(
        of entity: GameEntityHandle, isOpen: Bool, in game: inout Game
    ) throws(EngineError)

    /// Returns whether two areas are connected through open portals (`trap_AreasConnected`).
    ///
    /// - Parameters:
    ///   - first: An area's number.
    ///   - second: Another area's number.
    /// - Returns: `true` when they are.
    /// - Throws: `EngineError.drop` when there is no map.
    func areasConnected(_ first: Int, _ second: Int) throws(EngineError) -> Bool

    /// Returns the entities whose boxes touch a box (`trap_EntitiesInBox`).
    ///
    /// - Parameters:
    ///   - box: The box, in world coordinates.
    ///   - limit: The most entities to list.
    ///   - game: The module.
    /// - Returns: The entities' numbers.
    /// - Throws: `EngineError.drop` when an entity's number is impossible, or there is no map.
    func entities<Game: GameState & ~Copyable>(
        in box: Bounds, limit: Int, in game: inout Game
    ) throws(EngineError) -> [Int]

    /// Returns whether a box touches an entity (`trap_EntityContact` and `trap_EntityContactCapsule`).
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
    ) throws(EngineError) -> Bool
}
