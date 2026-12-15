// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// What every client's snapshot is built from in one frame: the level and the game's entities, read once and then
/// never changed (D-11).
///
/// id's `SV_BuildClientSnapshot` (`sv_snapshot.c`) reads the world and the module's entities afresh for each
/// client. Nothing changes them between one client and the next, since sending touches neither, so the server reads
/// them once into a scene after the game's frame. The clients' views are then found from the scene, all at once or
/// one after another, with the same result.
///
/// ```swift
/// let scene = try SnapshotScene(world: world, layout: layout, in: machine.memory)
/// var view = SnapshotView(excluding: own)
/// try view.addEntities(visibleFrom: eye, to: player.clientNumber, in: scene)
/// ```
struct SnapshotScene: Sendable {
    /// The level's collision map, for its leaves, clusters and visibility.
    let map: CollisionMap

    /// Which of the level's areas are connected, as its doors leave them.
    let areas: AreaConnections

    /// Where each entity is linked: its areas and clusters, by entity number.
    let places: [EntityPlace]

    /// What the snapshot needs of each of the game's entities, by number.
    let entities: [SceneEntity]

    /// Reads a scene from the world and the module's entities.
    ///
    /// - Parameters:
    ///   - world: The level's map, areas and entity places.
    ///   - layout: Where a bytecode module keeps its entities, and how many it uses.
    ///   - game: The module's entities.
    /// - Throws: `EngineError.drop` when the module doesn't have one of the entities it uses.
    init<Game: GameState & ~Copyable>(
        world: borrowing ServerWorld, layout: GameStateLayout, in game: borrowing Game
    ) throws(EngineError) {
        map = world.map
        areas = world.areas
        places = world.places
        var read: [SceneEntity] = []
        read.reserveCapacity(layout.entityCount)
        for number in 0..<layout.entityCount {
            let entity: GameEntityHandle
            do { entity = try game.entityHandle(number, in: layout) } catch { throw .drop("\(error)") }
            read.append(SceneEntity(at: entity, in: game))
        }
        self.entities = read
    }
}

/// What a snapshot needs of one of the game's entities (`sharedEntity_t`, `g_public.h`).
///
/// The scene reads one for each entity the module has. An entity that isn't linked is never sent, so only its
/// link is read.
///
/// ```swift
/// let entity = SceneEntity(at: door, in: machine.memory)
/// if entity.isLinked, entity.flags.contains(.broadcast) { view.add(number) }
/// ```
struct SceneEntity: Sendable {
    /// A Boolean value that indicates whether the entity is linked into the world (`r.linked`).
    var isLinked = false

    /// How the server treats the entity (`r.svFlags`).
    var flags = ServerEntityFlags()

    /// The one client the entity is for or kept from, or the mask of clients that may have it (`r.singleClient`).
    var singleClient: Int32 = 0

    /// For a portal, the distance in world units beyond which nothing is seen through it, or 0 for no limit
    /// (`s.generic1`).
    var portalRange: Int32 = 0

    /// For a portal, where it is (`s.origin`).
    var origin = Vector3.zero

    /// For a portal, where its camera is (`s.origin2`).
    var cameraOrigin = Vector3.zero

    /// The state sent to clients that see the entity.
    var state = EntityState()

    /// Reads an entity.
    ///
    /// - Parameters:
    ///   - address: The entity.
    ///   - game: The module's entities.
    init<Game: GameState & ~Copyable>(at address: GameEntityHandle, in game: borrowing Game) {
        isLinked = game.number(.isLinked, at: address) != 0
        guard isLinked else { return }
        flags = game.flags(of: address)
        singleClient = game.number(.singleClient, at: address)
        portalRange = game.number(.generic1, at: address)
        origin = game.vector(.stateOrigin, at: address)
        cameraOrigin = game.vector(.stateOrigin2, at: address)
        state = game.entityState(at: address)
    }
}
