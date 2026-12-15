// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The server's bookkeeping of snapshots across all clients (`svs.snapFlagServerBit`, `svs.numSnapshotEntities`,
/// `svs.nextSnapshotEntities`, `server.h`).
///
/// id copies the entities of every snapshot into one ring of `numSnapshotEntities` states, shared by all clients,
/// and numbers each copy with a counter that only grows. A frame remembers the number of its first entity; once
/// the ring has gone round past it, a client can no longer be sent a change against that frame. The port keeps each
/// frame's entities with the frame and keeps only the counter and the ring's size, which give the same answer.
///
/// ```swift
/// bridge.snapshots.entityCapacity = SnapshotBuilder.entityCapacity(clientCount: 8, isDedicated: true)
/// bridge.snapshots.nextEntity = 0
/// ```
struct SnapshotBuilder: Sendable {
    /// The bit that tells clients a snapshot is from a new level (`svs.snapFlagServerBit`): 0 or
    /// ``serverCountFlag``.
    var serverBit: Int32 = 0

    /// How many entity states the shared ring holds (`svs.numSnapshotEntities`).
    var entityCapacity = 0

    /// The number the next entity copied into a snapshot gets (`svs.nextSnapshotEntities`).
    var nextEntity = 0

    /// The flag that a snapshot was delayed by the client's rate (`SNAPFLAG_RATE_DELAYED`).
    static let rateDelayedFlag: Int32 = 1

    /// The flag that the client isn't in the world yet, or is a zombie (`SNAPFLAG_NOT_ACTIVE`).
    static let notActiveFlag: Int32 = 2

    /// The bit toggled each time a level is spawned (`SNAPFLAG_SERVERCOUNT`).
    static let serverCountFlag: Int32 = 4

    /// The most entities a snapshot holds; any more are left out in silence (`MAX_SNAPSHOT_ENTITIES`).
    static let entityLimit = 1024

    /// The size of a snapshot's area bits in bytes (`MAX_MAP_AREA_BYTES`).
    static let areaByteLimit = 32

    /// The counter's limit, past which id stops the game (`sv_snapshot.c`); the server frame restarts the level
    /// well before it.
    static let entityCounterLimit = 0x7FFF_FFFE

    /// Returns the size of the shared ring for a number of client slots (`SV_Startup`, `sv_init.c`).
    ///
    /// A dedicated server keeps 64 entities for each of the 32 frames of each client; a listen server, which
    /// mostly serves its own player, keeps 4 frames' worth.
    ///
    /// - Parameters:
    ///   - clientCount: The number of client slots (`sv_maxclients`).
    ///   - isDedicated: Whether the server is dedicated (`dedicated` is not 0).
    /// - Returns: The number of entity states.
    static func entityCapacity(clientCount: Int, isDedicated: Bool) -> Int {
        clientCount * (isDedicated ? ClientFrame.count : 4) * 64
    }
}

/// What one client is shown in a snapshot: the entities it can see and the areas it can see into
/// (`snapshotEntityNumbers_t` and `clientSnapshot_t.areabits`, `sv_snapshot.c`).
///
/// A view starts empty and gathers entities from the client's eye, then from the camera of each portal it sees,
/// as `SV_AddEntitiesVisibleFromPoint` does. Each entity is added once, and the client's own entity never, since
/// the client rebuilds it from its player state.
///
/// ```swift
/// var view = SnapshotView(excluding: player.clientNumber)
/// try view.addEntities(visibleFrom: eye, to: player.clientNumber, in: scene)
/// ```
struct SnapshotView {
    /// The numbers of the entities shown, in the order they were found.
    private(set) var numbers: [Int32] = []

    /// A bit for each area connected to a place the client sees from, the lowest bit of the first byte for area 0.
    private(set) var areaBits = [UInt8](repeating: 0, count: SnapshotBuilder.areaByteLimit)

    /// The number of bytes of ``areaBits`` that the map's areas need.
    private(set) var areaByteCount = 0

    /// Whether each entity was added already, or is the client's own (`svEntity_t.snapshotCounter`).
    private var isAdded = [Bool](repeating: false, count: EntityState.maximumCount)

    /// Creates an empty view that will leave out the client's own entity.
    ///
    /// - Parameter own: The client's entity number, from its player state.
    init(excluding own: Int) { isAdded[own] = true }

    /// Adds the entities visible from a point, and through any portal seen from there
    /// (`SV_AddEntitiesVisibleFromPoint`, `sv_snapshot.c`).
    ///
    /// An entity is visible when it is linked, its flags let this client have it, an area it is in is connected to
    /// the point's area, and a cluster it touches is in the potentially visible set of the point's cluster. An
    /// entity flagged as broadcast is always added.
    ///
    /// id's check of an entity that touches more clusters than it keeps is kept as it is: it tries the clusters
    /// from the last one kept up to the last one touched, and counts the entity as hidden when the last of those is
    /// the one it sees, and as visible when it sees none.
    ///
    /// - Parameters:
    ///   - origin: The point, in world units.
    ///   - client: The client's number, from its player state, for the flags that name clients.
    ///   - scene: The level and the game's entities as the frame left them.
    /// - Throws: `EngineError.drop` when an entity flagged with a client mask is checked for a client of 32 or more.
    mutating func addEntities(
        visibleFrom origin: Vector3, to client: Int32, in scene: SnapshotScene
    ) throws(EngineError) {
        let leaf = scene.map.leafs[scene.map.leafIndex(at: origin)]
        scene.areas.insertBits(ofAreasConnectedTo: leaf.area, into: &areaBits)
        areaByteCount = scene.areas.byteCount
        for (number, entity) in scene.entities.enumerated() where entity.isLinked {
            guard try isSent(entity.flags, single: entity.singleClient, to: client), !isAdded[number] else { continue }
            if entity.flags.contains(.broadcast) {
                add(number)
                continue
            }
            let place = scene.places[number]
            guard
                scene.areas.areConnected(leaf.area, place.area)
                    || scene.areas.areConnected(leaf.area, place.secondArea),
                Self.isSeen(place, from: leaf.cluster, in: scene.map)
            else { continue }
            add(number)
            guard entity.flags.contains(.portal) else { continue }
            if entity.portalRange != 0 {
                let offset = entity.origin - origin
                if offset.dot(offset) > Float(entity.portalRange) * Float(entity.portalRange) { continue }
            }
            try addEntities(visibleFrom: entity.cameraOrigin, to: client, in: scene)
        }
    }

    /// Returns the entity numbers in increasing order, as delta compression needs them (`SV_QsortEntityNumbers`).
    ///
    /// - Returns: The numbers.
    func sortedNumbers() -> [Int32] { numbers.sorted() }

    /// Returns the area bits inverted, so that a set bit marks an area the client can't see, as the renderer wants
    /// them.
    ///
    /// - Returns: All ``SnapshotBuilder/areaByteLimit`` bytes.
    func hiddenAreaBits() -> [UInt8] { areaBits.map { ~$0 } }

    /// Marks an entity as added, and adds it if the view has room (`SV_AddEntToSnapshot`).
    ///
    /// - Parameter number: The entity's number.
    private mutating func add(_ number: Int) {
        isAdded[number] = true
        if numbers.count < SnapshotBuilder.entityLimit { numbers.append(Int32(number)) }
    }

    /// Returns `true` if an entity's flags let a client have it; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - flags: The entity's flags.
    ///   - single: The entity's single client, or its mask of clients.
    ///   - client: The client's number.
    /// - Returns: Whether the client may have the entity.
    /// - Throws: `EngineError.drop` for a client mask and a client of 32 or more, as id does.
    private func isSent(_ flags: ServerEntityFlags, single: Int32, to client: Int32) throws(EngineError) -> Bool {
        if flags.contains(.noClient) { return false }
        if flags.contains(.singleClient), single != client { return false }
        if flags.contains(.notSingleClient), single == client { return false }
        if flags.contains(.clientMask) {
            guard client < 32 else { throw .drop("SVF_CLIENTMASK: cientNum > 32\n") }
            if ~single & (1 << client) != 0 { return false }
        }
        return true
    }

    /// Returns `true` if a cluster that an entity touches is potentially visible from a cluster; otherwise,
    /// `false`.
    ///
    /// - Parameters:
    ///   - place: Where the entity is.
    ///   - viewer: The cluster looked from.
    ///   - map: The level's map.
    /// - Returns: Whether the entity is seen, with id's check of the clusters it couldn't keep.
    private static func isSeen(_ place: EntityPlace, from viewer: Int, in map: CollisionMap) -> Bool {
        guard let last = place.clusters.last else { return false }
        if place.clusters.contains(where: { map.canSee($0, from: viewer) }) { return true }
        guard place.lastCluster != 0 else { return false }
        var cluster = last
        while cluster <= place.lastCluster, !map.canSee(cluster, from: viewer) { cluster += 1 }
        return cluster != place.lastCluster
    }
}
