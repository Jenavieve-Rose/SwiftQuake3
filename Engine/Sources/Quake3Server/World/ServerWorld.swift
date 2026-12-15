// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The map and where the game's entities are in it (`sv_world.c`).
///
/// The entities themselves stay in the game module, which every call gets as a `GameState`. The module has to link an entity
/// again after it moves one.
///
/// ```swift
/// var world = ServerWorld(map: map)
/// try world.link(door, in: &machine.memory)
/// let hit = try world.trace(query, passing: player, among: layout, in: machine.memory)
/// ```
struct ServerWorld: ~Copyable {
    /// The number that stands for no entity (`ENTITYNUM_NONE`, `q_shared.h`).
    static let noEntity: Int32 = 1023

    /// The number that stands for the map (`ENTITYNUM_WORLD`).
    static let mapEntity: Int32 = 1022

    /// The ``EntityState/solid`` of an entity whose shape is a model of the map (`SOLID_BMODEL`).
    static let mapModelSolid: Int32 = 0xFF_FFFF

    /// The most leafs that are looked at to place an entity (`MAX_TOTAL_ENT_LEAFS`).
    private static let leafLimit = 128

    /// The map.
    let map: CollisionMap

    /// Where each entity was when it was linked.
    private(set) var places = [EntityPlace](repeating: EntityPlace(), count: EntityState.maximumCount)

    /// The part of the world that each entity is kept in, or `nil` when it isn't linked.
    private var sectorIndexes = [Int?](repeating: nil, count: EntityState.maximumCount)

    /// The entities by part of the world.
    private var sectors: WorldSectors

    /// The leafs of the entity that is being linked, kept for its memory.
    private var leafs = LeafList(limit: leafLimit)

    /// What traces work with, kept for its memory.
    var workspace = TraceWorkspace()

    /// Which areas the map's portals connect, which doors open and close (`CM_AdjustAreaPortalState`).
    var areas: AreaConnections

    /// Creates a world without entities.
    ///
    /// - Parameter map: The map.
    init(map: CollisionMap) {
        self.map = map
        sectors = WorldSectors(world: map.bounds(of: .world))
        areas = AreaConnections(areaCount: map.areaCount)
    }

    /// The number of entities in each part of the world, for `sectorlist`.
    var sectorCounts: [Int] { sectors.entityCounts }

    /// Returns the number of a shared entity as an index (`SV_SvEntityForGentity`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: The index.
    /// - Throws: `EngineError.drop` when no entity can have the number.
    static func index<Game: GameState & ~Copyable>(of entity: GameEntityHandle, in game: borrowing Game)
        throws(EngineError) -> Int
    {
        let number = Int(game.number(.number, at: entity))
        guard 0..<EntityState.maximumCount ~= number else { throw .drop("SV_SvEntityForGentity: bad gEnt") }
        return number
    }

    /// Takes an entity out of the world (`SV_UnlinkEntity`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Throws: `EngineError.drop` when the entity's number is impossible.
    mutating func unlink<Game: GameState & ~Copyable>(_ entity: GameEntityHandle, in game: inout Game)
        throws(EngineError)
    {
        let number = try Self.index(of: entity, in: game)
        game.setNumber(.isLinked, at: entity, to: 0)
        guard let sector = sectorIndexes[number] else { return }
        sectorIndexes[number] = nil
        sectors.remove(number, from: sector)
    }

    /// Puts an entity where it is now (`SV_LinkEntity`).
    ///
    /// The entity gets its box in the world and its packed size. One that is all outside the map stays unlinked.
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: `true` if the entity is in more than two areas, which id reports to developers; otherwise, `false`.
    /// - Throws: `EngineError.drop` when the entity's number is impossible.
    @discardableResult
    mutating func link<Game: GameState & ~Copyable>(_ entity: GameEntityHandle, in game: inout Game) throws(EngineError)
        -> Bool
    {
        let number = try Self.index(of: entity, in: game)
        if sectorIndexes[number] != nil { try unlink(entity, in: &game) }
        game.setNumber(.solid, at: entity, to: Self.packedSize(of: entity, in: game))
        let box = Self.worldBounds(of: entity, in: game)
        game.setVector(.worldMinimums, at: entity, to: box.minimum)
        game.setVector(.worldMaximums, at: entity, to: box.maximum)

        map.findLeafs(touching: box, into: &leafs)
        places[number] = EntityPlace(leafs: leafs, in: map)
        guard !leafs.leafs.isEmpty else { return false }
        game.setNumber(.linkCount, at: entity, to: game.number(.linkCount, at: entity) &+ 1)
        sectorIndexes[number] = sectors.insert(number, in: box)
        game.setNumber(.isLinked, at: entity, to: 1)
        return places[number].isInThreeAreas
    }

    /// Gives an entity the shape of a part of the map, and links it (`SV_SetBrushModel`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - name: The part's name: a star and its number.
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: What ``link(_:in:)`` does.
    /// - Throws: `EngineError.drop` when the map has no such part, or the entity's number is impossible.
    @discardableResult
    mutating func setMapModel<Game: GameState & ~Copyable>(
        _ name: String, of entity: GameEntityHandle, in game: inout Game
    ) throws(EngineError) -> Bool {
        let bytes = name.gameBytes
        guard bytes.first == UInt8(ascii: "*") else {
            throw .drop("SV_SetBrushModel: \(name) isn't a brush model")
        }
        let index = String(gameBytes: bytes.dropFirst()).integerPrefix
        game.setNumber(.modelIndex, at: entity, to: index)
        let box = map.bounds(of: try map.model(at: Int(index)))
        game.setVector(.minimums, at: entity, to: box.minimum)
        game.setVector(.maximums, at: entity, to: box.maximum)
        game.setNumber(.isMapModel, at: entity, to: 1)
        // What is in the solids isn't known here, so it could be anything.
        game.setNumber(.contents, at: entity, to: -1)
        return try link(entity, in: &game)
    }

    /// Returns the entities in a box (`SV_AreaEntities`).
    ///
    /// - Parameters:
    ///   - box: The box.
    ///   - limit: The most entities to list.
    ///   - layout: Where a bytecode module keeps its entities.
    ///   - game: The module's entities.
    /// - Returns: The entities' numbers, and how often id would print that there are too many.
    /// - Throws: `VMError.Reason.invalidAddress` when the module has no such entity.
    func entities<Game: GameState & ~Copyable>(
        in box: Bounds, limit: Int = EntityState.maximumCount, among layout: GameStateLayout,
        in game: borrowing Game
    ) throws(VMError.Reason) -> (numbers: [Int], overflowCount: Int) {
        try sectors.entities(in: box, limit: limit) { number throws(VMError.Reason) in
            let entity = try game.entityHandle(number, in: layout)
            return Bounds(
                minimum: game.vector(.worldMinimums, at: entity), maximum: game.vector(.worldMaximums, at: entity))
        }
    }

    /// Returns the size that clients predict an entity with.
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: The size in its packed form, or 0 for an entity that nothing bumps into.
    private static func packedSize<Game: GameState & ~Copyable>(of entity: GameEntityHandle, in game: borrowing Game)
        -> Int32
    {
        if game.number(.isMapModel, at: entity) != 0 { return mapModelSolid }
        return game.contents(of: entity).isDisjoint(with: [.solid, .body]) ? 0 : game.box(of: entity).packedSize
    }

    /// Returns the space an entity takes up in the world, a unit larger on every side.
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: The box.
    private static func worldBounds<Game: GameState & ~Copyable>(of entity: GameEntityHandle, in game: borrowing Game)
        -> Bounds
    {
        let origin = game.vector(.origin, at: entity)
        var box = game.box(of: entity)
        if game.number(.isMapModel, at: entity) != 0, any(game.vector(.angles, at: entity) .!= Vector3()) {
            let radius = Vector3(repeating: box.radius)
            box = Bounds(minimum: Vector3() - radius, maximum: radius)
        }
        let margin = Vector3(repeating: 1)
        return Bounds(minimum: origin + box.minimum - margin, maximum: origin + box.maximum + margin)
    }
}
