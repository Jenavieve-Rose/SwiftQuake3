// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3VM

/// What the game asks of the world besides traces: contact, sight and doors (`sv_world.c`, `sv_game.c`).
extension ServerWorld {
    /// Returns whether a box touches an entity (`SV_EntityContact`, `sv_world.c`).
    ///
    /// The entity is turned by its angles for collision whatever its shape, as in id's.
    ///
    /// - Parameters:
    ///   - box: The box, in world coordinates.
    ///   - entity: The entity.
    ///   - shape: Whether the box is a box or a capsule.
    ///   - game: The game module's entities.
    /// - Returns: `true` when they overlap.
    /// - Throws: `VMError.Reason` when the entity names a part the map doesn't have.
    mutating func touches<Game: GameState & ~Copyable>(
        _ box: Bounds, entity: GameEntityHandle, shape: TraceQuery.Shape, in game: borrowing Game
    ) throws(VMError.Reason) -> Bool {
        let angles = game.vector(.angles, at: entity)
        var query = TraceQuery(
            start: Vector3(), end: Vector3(), box: box, shape: shape, mask: ContentFlags(rawValue: .max),
            model: try model(of: entity, in: game))
        query.placement = ModelPlacement(
            origin: game.vector(.origin, at: entity), angles: Angles(pitch: angles.x, yaw: angles.y, roll: angles.z))
        return map.trace(query, using: &workspace).startsInSolid
    }

    /// Returns whether one point can see another (`SV_inPVS` and `SV_inPVSIgnorePortals`, `sv_game.c`).
    ///
    /// A point outside every cluster is never seen; id reads the byte in front of the visibility row there.
    ///
    /// - Parameters:
    ///   - target: The point to look at.
    ///   - viewer: The point to look from.
    ///   - ignoringPortals: `true` to leave out whether the areas are connected.
    /// - Returns: `true` when the map's visibility, and the open doors unless ignored, allow it.
    func canSee(_ target: Vector3, from viewer: Vector3, ignoringPortals: Bool) -> Bool {
        let from = map.leafs[map.leafIndex(at: viewer)]
        let to = map.leafs[map.leafIndex(at: target)]
        guard map.canSee(to.cluster, from: from.cluster) else { return false }
        return ignoringPortals || areas.areConnected(from.area, to.area)
    }

    /// Opens or closes the portal between the two areas an entity is in (`SV_AdjustAreaPortalState`, `sv_game.c`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - isOpen: Whether the portal opens.
    /// - Throws: `EngineError.drop` when the areas are outside the map.
    mutating func adjustPortal(of entity: Int, isOpen: Bool) throws(EngineError) {
        let place = places[entity]
        guard place.secondArea != -1 else { return }
        try areas.adjustPortal(between: place.area, and: place.secondArea, isOpen: isOpen)
    }
}
