// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

extension ServerWorld {
    /// What a trace found, and which entity it was (`trace_t`, `q_shared.h`).
    struct Hit: Equatable, Sendable {
        /// What the trace found.
        var result: TraceResult

        /// The entity that was hit, ``ServerWorld/mapEntity`` or ``ServerWorld/noEntity``.
        var entity: Int32
    }

    /// Moves a box through the map and the entities in it (`SV_Trace`).
    ///
    /// - Parameters:
    ///   - query: The box and its way. Its model isn't used.
    ///   - passed: The entity that moves, which isn't in its own way. Nor is what it fired, or what its owner did.
    ///   - layout: Where a bytecode module keeps its entities.
    ///   - game: The game module's entities.
    /// - Returns: What stops the box first.
    /// - Throws: `VMError.Reason` when the module has no such entity, or has a model that the map doesn't.
    mutating func trace<Game: GameState & ~Copyable>(
        _ query: TraceQuery, passing passed: Int32, among layout: GameStateLayout, in game: borrowing Game
    ) throws(VMError.Reason) -> Hit {
        var query = query
        query.model = .world
        query.placement = nil
        let result = map.trace(query, using: &workspace)
        var hit = Hit(result: result, entity: result.fraction != 1 ? Self.mapEntity : Self.noEntity)
        guard result.fraction != 0 else { return hit }

        var passedOwner: Int32 = -1
        if passed != Self.noEntity {
            let owner = try Self.owner(ofPassed: passed, among: layout, in: game)
            if owner != Self.noEntity { passedOwner = owner }
        }
        for number in try entities(in: query.sweptBounds, among: layout, in: game).numbers {
            guard !hit.result.isAllSolid else { break }
            let entity = try game.entityHandle(number, in: layout)
            let owner = game.number(.owner, at: entity)
            if passed != Self.noEntity, number == passed || owner == passed || owner == passedOwner { continue }
            guard !game.contents(of: entity).isDisjoint(with: query.mask) else { continue }
            let other = try clip(query, to: entity, in: game)
            if other.isAllSolid || other.startsInSolid { hit.result.noteSolidStart(of: other) }
            if other.fraction < hit.result.fraction {
                let wasInSolid = hit.result.startsInSolid
                hit = Hit(result: other, entity: game.number(.number, at: entity))
                if wasInSolid { hit.result.startsInSolid = true }
            }
        }
        return hit
    }

    /// Returns the owner of the entity a trace passes, as `SV_ClipMoveToEntities` reads it (`sv_world.c`).
    ///
    /// The bot library passes -1, which is no entity, when it drops a floating item to the floor
    /// (`BotInitLevelItems`, `be_ai_goal.c`). id's `SV_GentityNum` then points before `g_entities`, and the
    /// server reads the owner from the module's memory there: in the retail `qagame.qvm` that word is 0. A bytecode
    /// module gives the same word here. The native module keeps nothing before its entities, so a number outside
    /// them has no owner (`Reference/DIFFERENCES.md`).
    ///
    /// ```swift
    /// let owner = try ServerWorld.owner(ofPassed: -1, among: layout, in: game)
    /// ```
    ///
    /// - Parameters:
    ///   - passed: The entity's number, which isn't ``noEntity``.
    ///   - layout: Where a bytecode module keeps its entities; a native module's has no stride.
    ///   - game: The game module's entities.
    /// - Returns: The owner's number, ``noEntity`` for none.
    /// - Throws: `VMError.Reason` when a number inside the array has no entity.
    static func owner<Game: GameState & ~Copyable>(
        ofPassed passed: Int32, among layout: GameStateLayout, in game: borrowing Game
    ) throws(VMError.Reason) -> Int32 {
        if 0..<Int32(EntityState.maximumCount) ~= passed {
            return game.number(.owner, at: try game.entityHandle(Int(passed), in: layout))
        }
        guard layout.entityStride > 0 else { return noEntity }
        // Bytecode memory masks the address, as the interpreter's own loads do.
        return game.number(.owner, at: GameEntityHandle(rawValue: layout.entityStart &+ passed &* layout.entityStride))
    }

    /// Moves a box against one entity and nothing else (`SV_ClipToEntity`).
    ///
    /// - Parameters:
    ///   - query: The box and its way. Its model isn't used.
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: What the entity does to the box.
    /// - Throws: `VMError.Reason.host` when the entity has a model that the map doesn't.
    mutating func clip<Game: GameState & ~Copyable>(
        _ query: TraceQuery, to entity: GameEntityHandle, in game: borrowing Game
    ) throws(VMError.Reason) -> TraceResult {
        var query = query
        query.model = try model(of: entity, in: game)
        let isMapModel = game.number(.isMapModel, at: entity) != 0
        let angles = isMapModel ? game.vector(.angles, at: entity) : Vector3()
        query.placement = ModelPlacement(
            origin: game.vector(.origin, at: entity), angles: Angles(pitch: angles.x, yaw: angles.y, roll: angles.z))
        return map.trace(query, using: &workspace)
    }

    /// Returns what fills the place a point is in, entities included (`SV_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - passed: An entity that doesn't count.
    ///   - layout: Where a bytecode module keeps its entities.
    ///   - game: The game module's entities.
    /// - Returns: The contents of everything the point is in.
    /// - Throws: `VMError.Reason` when the module has no such entity, or has a model that the map doesn't.
    func contents<Game: GameState & ~Copyable>(
        at point: Vector3, passing passed: Int32, among layout: GameStateLayout, in game: borrowing Game
    ) throws(VMError.Reason) -> ContentFlags {
        var contents = map.contents(at: point)
        let box = Bounds(minimum: point, maximum: point)
        for number in try entities(in: box, among: layout, in: game).numbers where number != passed {
            let entity = try game.entityHandle(number, in: layout)
            // id takes the place that clients are told here, not the one for collision.
            let state = game.entityState(at: entity)
            let angles = Angles(pitch: state.angles.x, yaw: state.angles.y, roll: state.angles.z)
            contents.formUnion(
                map.contents(
                    at: point, in: try model(of: entity, in: game),
                    placement: ModelPlacement(origin: state.origin, angles: angles)))
        }
        return contents
    }

    /// Returns the shape of an entity (`SV_ClipHandleForEntity`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - game: The game module's entities.
    /// - Returns: The shape.
    /// - Throws: `VMError.Reason.host` when it is a model that the map doesn't have.
    func model<Game: GameState & ~Copyable>(of entity: GameEntityHandle, in game: borrowing Game) throws(VMError.Reason)
        -> ClipModel
    {
        guard game.number(.isMapModel, at: entity) == 0 else {
            do { return try map.model(at: Int(game.number(.modelIndex, at: entity))) } catch { throw .host(error) }
        }
        let isCapsule = game.number(.flags, at: entity) & ServerEntityFlags.capsule.rawValue != 0
        return isCapsule ? .capsule(game.box(of: entity)) : .box(game.box(of: entity))
    }
}

extension TraceQuery {
    /// The box round everything the moving box passes, a unit larger on every side (`SV_Trace`).
    fileprivate var sweptBounds: Bounds {
        let margin = Vector3(repeating: 1)
        let isForward = end .> start
        let low = end.replacing(with: start, where: isForward)
        let high = start.replacing(with: end, where: isForward)
        return Bounds(minimum: low + box.minimum - margin, maximum: high + box.maximum + margin)
    }
}

extension TraceResult {
    /// Notes that the start is inside something, as another trace found.
    ///
    /// - Parameter other: The other trace, which starts in something solid.
    fileprivate mutating func noteSolidStart(of other: TraceResult) {
        if other.isAllSolid { isAllSolid = true } else { startsInSolid = true }
    }
}
