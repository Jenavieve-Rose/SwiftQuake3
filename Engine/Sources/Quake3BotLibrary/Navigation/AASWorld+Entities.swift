// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_entity.c (`AAS_UpdateEntity`, `AAS_EntityInfo`, `AAS_EntityOrigin`,
// `AAS_EntityModelindex`, `AAS_EntityType`, `AAS_EntityModelNum`, `AAS_OriginOfMoverWithModelNum`,
// `AAS_EntitySize`, `AAS_NearestEntity`, `AAS_NextEntity`), botlib/be_aas_bspq3.c (`AAS_BSPModelMinsMaxsOrigin`)

public import Quake3Foundation

extension AASWorld {
    /// The entity type of movers, whose models the library finds by number (`ET_MOVER`, `be_aas_entity.c`).
    static let moverType: Int32 = 4

    /// Takes an entity's state for this frame and relinks it into the areas when it moved or changed size
    /// (`AAS_UpdateEntity`).
    ///
    /// Without a state the entity is unlinked. Otherwise the state is kept in the entity's information, which
    /// becomes valid, with the time since its last update. The entity is linked again, in the first frame after
    /// setup always and later when its origin, its box or (for a model) its angles changed: into every area where a
    /// standing player's box could touch the entity's box. A model's box is the engine's
    /// (`BSPModelMinsMaxsOrigin`); the world entity is never linked.
    ///
    /// ```swift
    /// let status = world.updateEntity(number, state: state, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The entity's number, from 0 to ``maximumEntities`` less 1.
    ///   - state: The entity's state, or `nil` to unlink it.
    ///   - engine: The engine, for models' boxes and messages.
    /// - Returns: ``BotLibraryStatus/noAASFile`` when no file is loaded, ``BotLibraryStatus/invalidEntityNumber``
    ///   for a number out of range, and ``BotLibraryStatus/noError`` otherwise.
    public mutating func updateEntity(
        _ entity: Int32, state: BotEntityState?, engine: some BotLibraryImport
    ) -> BotLibraryStatus {
        guard isLoaded else {
            engine.print(.message, "AAS_UpdateEntity: not loaded\n")
            return .noAASFile
        }
        // id indexed its array unchecked; the interface checks the number first.
        guard entities.indices.contains(Int(entity)) else { return .invalidEntityNumber }
        let index = Int(entity)
        guard let state else {
            links.unlink(from: entities[index].firstAreaLink)
            entities[index].firstAreaLink = nil
            return .noError
        }
        var info = entities[index].info
        info.updateInterval = time - info.lastUpdateTime
        info.type = state.type
        info.flags = state.flags
        info.lastUpdateTime = time
        info.lastVisibleOrigin = info.origin
        info.oldOrigin = state.oldOrigin
        info.solid = state.solid
        info.groundEntity = state.groundEntity
        info.modelIndex = state.modelIndex
        info.modelIndex2 = state.modelIndex2
        info.frame = state.frame
        info.event = state.event
        info.eventParameter = state.eventParameter
        info.powerups = state.powerups
        info.weapon = state.weapon
        info.legsAnimation = state.legsAnimation
        info.torsoAnimation = state.torsoAnimation
        info.number = entity
        info.isValid = true
        var relink = frameCount == 1
        if info.solid == BotEntityState.solidModel {
            if state.angles != info.angles {
                info.angles = state.angles
                relink = true
            }
            let bounds = engine.modelBounds(model: info.modelIndex, angles: info.angles)
            info.mins = bounds.mins
            info.maxs = bounds.maxs
        } else if info.solid == BotEntityState.solidBox {
            if state.mins != info.mins || state.maxs != info.maxs {
                info.mins = state.mins
                info.maxs = state.maxs
                relink = true
            }
            info.angles = state.angles
        }
        if state.origin != info.origin {
            info.origin = state.origin
            relink = true
        }
        entities[index].info = info
        if relink && entity != Self.worldEntity {
            links.unlink(from: entities[index].firstAreaLink)
            entities[index].firstAreaLink = linkClientBox(
                mins: info.mins + info.origin, maxs: info.maxs + info.origin,
                entity: entity, presence: .normal, engine: engine)
        }
        return .noError
    }

    /// Returns what the library knows of an entity (`AAS_EntityInfo`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a fatal message is printed before the map is initialized or for a number out of range.
    /// - Returns: The information, all zeros after a fatal message.
    public func entityInfo(_ entity: Int32, engine: some BotLibraryImport) -> AASEntityInfo {
        guard isInitialized else {
            engine.print(.fatal, "AAS_EntityInfo: aasworld not initialized\n")
            return AASEntityInfo()
        }
        guard entities.indices.contains(Int(entity)) else {
            engine.print(.fatal, "AAS_EntityInfo: entnum \(entity) out of range\n")
            return AASEntityInfo()
        }
        return entities[Int(entity)].info
    }

    /// Returns an entity's origin (`AAS_EntityOrigin`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a fatal message is printed for a number out of range.
    /// - Returns: The origin, or zero for a number out of range.
    public func entityOrigin(_ entity: Int32, engine: some BotLibraryImport) -> Vector3 {
        guard entities.indices.contains(Int(entity)) else {
            engine.print(.fatal, "AAS_EntityOrigin: entnum \(entity) out of range\n")
            return .zero
        }
        return entities[Int(entity)].info.origin
    }

    /// Returns an entity's model (`AAS_EntityModelindex`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a fatal message is printed for a number out of range.
    /// - Returns: The model, or 0 for a number out of range.
    public func entityModelIndex(_ entity: Int32, engine: some BotLibraryImport) -> Int32 {
        guard entities.indices.contains(Int(entity)) else {
            engine.print(.fatal, "AAS_EntityModelindex: entnum \(entity) out of range\n")
            return 0
        }
        return entities[Int(entity)].info.modelIndex
    }

    /// Returns an entity's type (`AAS_EntityType`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a fatal message is printed for a number out of range.
    /// - Returns: The type, or 0 before the map is initialized or for a number out of range.
    public func entityType(_ entity: Int32, engine: some BotLibraryImport) -> Int32 {
        guard isInitialized else { return 0 }
        guard entities.indices.contains(Int(entity)) else {
            engine.print(.fatal, "AAS_EntityType: entnum \(entity) out of range\n")
            return 0
        }
        return entities[Int(entity)].info.type
    }

    /// Returns an entity's model, once the map is initialized (`AAS_EntityModelNum`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a fatal message is printed for a number out of range.
    /// - Returns: The model, or 0 before the map is initialized or for a number out of range.
    public func entityModelNumber(_ entity: Int32, engine: some BotLibraryImport) -> Int32 {
        guard isInitialized else { return 0 }
        guard entities.indices.contains(Int(entity)) else {
            engine.print(.fatal, "AAS_EntityModelNum: entnum \(entity) out of range\n")
            return 0
        }
        return entities[Int(entity)].info.modelIndex
    }

    /// Returns the origin of the first mover with a model (`AAS_OriginOfMoverWithModelNum`).
    ///
    /// - Parameter model: The model.
    /// - Returns: The origin, or `nil` when no entity of the mover type has the model.
    public func originOfMover(withModel model: Int32) -> Vector3? {
        entities.first { $0.info.type == Self.moverType && $0.info.modelIndex == model }?.info.origin
    }

    /// Returns an entity's box, once the map is initialized (`AAS_EntitySize`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a fatal message is printed for a number out of range.
    /// - Returns: The box's corners, or `nil` before the map is initialized or for a number out of range, where
    ///   id's left the caller's vectors as they were.
    public func entitySize(_ entity: Int32, engine: some BotLibraryImport) -> (mins: Vector3, maxs: Vector3)? {
        guard isInitialized else { return nil }
        guard entities.indices.contains(Int(entity)) else {
            engine.print(.fatal, "AAS_EntitySize: entnum \(entity) out of range\n")
            return nil
        }
        return (entities[Int(entity)].info.mins, entities[Int(entity)].info.maxs)
    }

    /// Returns the entity with a model nearest a point within 40 units across (`AAS_NearestEntity`).
    ///
    /// Only entities less than 40 units away along x and along y count, each distance cut to a whole number first,
    /// as id's integer `abs` did; of those, the nearest closer than 99,999 units wins.
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: The model.
    /// - Returns: The entity's number, or 0 when none is near.
    public func nearestEntity(to point: Vector3, model: Int32) -> Int32 {
        var best: Int32 = 0
        var bestDistance: Float = 99999
        for (index, entity) in entities.enumerated() where entity.info.modelIndex == model {
            let direction = entity.info.origin - point
            guard Self.truncatedMagnitude(direction.x) < 40, Self.truncatedMagnitude(direction.y) < 40 else {
                continue
            }
            let distance = direction.length
            if distance < bestDistance {
                bestDistance = distance
                best = Int32(index)
            }
        }
        return best
    }

    /// Returns a float's magnitude as C's `abs` gives it after the float is converted to `int`.
    ///
    /// The conversion cuts towards zero and, on Apple silicon, saturates at the ends of `Int32` and makes NaN 0;
    /// `abs` of the smallest `Int32` is itself.
    ///
    /// ```swift
    /// AASWorld.truncatedMagnitude(-39.9)  // 39
    /// ```
    ///
    /// - Parameter value: The float.
    /// - Returns: The integer's magnitude.
    static func truncatedMagnitude(_ value: Float) -> Int32 {
        guard !value.isNaN else { return 0 }
        let whole = value.rounded(.towardZero)
        if whole >= 2_147_483_648 { return .max }
        if whole < -2_147_483_648 { return .min }
        let integer = Int32(whole)
        return integer == .min ? .min : abs(integer)
    }

    /// Returns the next entity updated since the frame started (`AAS_NextEntity`).
    ///
    /// - Parameter entity: An entity's number, or a negative number for the first.
    /// - Returns: The next valid entity's number, or 0 after the last or when no file is loaded.
    public func nextEntity(after entity: Int32) -> Int32 {
        guard isLoaded else { return 0 }
        var index = Int(max(entity, -1)) + 1
        while index < entities.count {
            if entities[index].info.isValid { return Int32(index) }
            index += 1
        }
        return 0
    }
}
