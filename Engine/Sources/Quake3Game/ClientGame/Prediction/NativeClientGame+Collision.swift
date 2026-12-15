// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Sorts the entities of the snapshot prediction moves through into triggers and solids
    /// (`CG_BuildSolidList`, `cg_predict.c`).
    ///
    /// The next snapshot is used when there is one and neither frame teleports.
    mutating func buildSolidList() {
        solidEntities = []
        triggerEntities = []
        let source =
            view.nextSnapshot != nil && !view.isNextFrameTeleport && !view.isThisFrameTeleport
            ? view.nextSnapshot : view.snapshot
        for state in source?.entities ?? [] {
            let index = Int(state.number)
            let entity = entities[index]
            let type = entity.currentState.entityType
            if type == EntityType.item.rawValue || type == EntityType.pushTrigger.rawValue
                || type == EntityType.teleportTrigger.rawValue
            {
                triggerEntities.append(index)
                continue
            }
            if entity.nextState.solid != 0 { solidEntities.append(index) }
        }
    }

    /// Returns where a box moving through the world and the solid entities stops (`CG_Trace`, `cg_predict.c`).
    ///
    /// - Parameters:
    ///   - start: The box's start.
    ///   - end: The box's end.
    ///   - box: The box around its origin.
    ///   - skipping: The entity that never stops the box, or -1 for none.
    ///   - mask: What stops the box.
    /// - Returns: The trace, with the number of the entity hit.
    /// - Throws: `EngineError` when no map is loaded.
    func clientTrace(
        from start: Vector3, to end: Vector3, box: Bounds, skipping: Int32, mask: ContentFlags
    ) throws(EngineError) -> TraceResult {
        try gameTrace(from: start, to: end, box: box, skipping: skipping, mask: mask).result
    }

    /// Returns where a box moving through the world and the solid entities stops, and what stopped it
    /// (`CG_Trace` and `CG_ClipMoveToEntities`, `cg_predict.c`).
    ///
    /// - Parameters:
    ///   - start: The box's start.
    ///   - end: The box's end.
    ///   - box: The box around its origin.
    ///   - skipping: The entity that never stops the box, or -1 for none.
    ///   - mask: What stops the box.
    /// - Returns: The trace, with the number of the entity hit.
    /// - Throws: `EngineError` when no map is loaded.
    func gameTrace(
        from start: Vector3, to end: Vector3, box: Bounds, skipping: Int32, mask: ContentFlags
    ) throws(EngineError) -> GameTrace {
        let world = try services.trace(from: start, to: end, box: box, model: 0, mask: mask, placement: nil)
        var result = GameTrace(world, entity: world.fraction != 1 ? GameRules.worldEntity : GameRules.noEntity)
        for index in solidEntities {
            let entity = entities[index]
            let state = entity.currentState
            if state.number == skipping { continue }
            let model: Int32
            let placement: ModelPlacement
            if state.solid == Self.brushModelSolid {
                model = try services.inlineModel(state.modelIndex)
                let origin = state.position.position(at: view.physicsTime)
                placement = ModelPlacement(origin: origin, angles: Self.angles(entity.lerpAngles))
            } else {
                model = services.temporaryBox(Self.box(fromSolid: state.solid))
                placement = ModelPlacement(origin: entity.lerpOrigin)
            }
            let trace = try services.trace(
                from: start, to: end, box: box, model: model, mask: mask, placement: placement)
            if trace.isAllSolid || trace.fraction < result.result.fraction {
                result = GameTrace(trace, entity: state.number)
            } else if trace.startsInSolid {
                result.result.startsInSolid = true
            }
            if result.result.isAllSolid { break }
        }
        return result
    }

    /// Returns the contents of the world and the solid brush entities at a point (`CG_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - skipping: The entity whose contents don't count.
    /// - Returns: The contents.
    /// - Throws: `EngineError` when no map is loaded.
    func pointContents(at point: Vector3, skipping: Int32) throws(EngineError) -> ContentFlags {
        var contents = try services.pointContents(point, model: 0)
        for index in solidEntities {
            let state = entities[index].currentState
            if state.number == skipping || state.solid != Self.brushModelSolid { continue }
            let model = try services.inlineModel(state.modelIndex)
            if model == 0 { continue }
            contents.formUnion(
                try services.transformedPointContents(point, model: model, origin: state.origin, angles: state.angles))
        }
        return contents
    }

    /// Returns a point moved with the mover an entity stands on, from one time to another
    /// (`CG_AdjustPositionForMover`, `cg_ents.c`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - mover: The entity stood on; anything but a mover leaves the point where it is.
    ///   - fromTime: The time the point is at.
    ///   - toTime: The time to move it to.
    /// - Returns: The moved point.
    func adjustedForMover(_ point: Vector3, mover: Int32, from fromTime: Int32, to toTime: Int32) -> Vector3 {
        guard mover > 0, mover < Self.normalEntityLimit else { return point }
        let state = entities[Int(mover)].currentState
        guard state.entityType == EntityType.mover.rawValue else { return point }
        let oldOrigin = state.position.position(at: fromTime)
        let origin = state.position.position(at: toTime)
        return point + (origin - oldOrigin)
    }

    /// Returns the box of an entity whose size is packed into its `solid` (`CG_ClipMoveToEntities`).
    ///
    /// The bits hold the half width (0 to 7), the depth below the origin (8 to 15), and the height above it
    /// plus 32 (16 to 23).
    ///
    /// - Parameter solid: The packed size.
    /// - Returns: The box.
    static func box(fromSolid solid: Int32) -> Bounds {
        let width = Float(solid & 255)
        let down = Float((solid >> 8) & 255)
        let up = Float(((solid >> 16) & 255) - 32)
        return Bounds(minimum: Vector3(-width, -width, -down), maximum: Vector3(width, width, up))
    }

    /// Returns angles as the collision model takes them.
    ///
    /// - Parameter angles: The pitch, yaw and roll in degrees.
    /// - Returns: The angles.
    static func angles(_ angles: Vector3) -> Angles { Angles(pitch: angles.x, yaw: angles.y, roll: angles.z) }

    /// The `solid` of an entity that is a brush model (`SOLID_BMODEL`).
    static let brushModelSolid: Int32 = 0xffffff

    /// The first entity number that is no real entity (`ENTITYNUM_MAX_NORMAL`).
    static let normalEntityLimit: Int32 = 1022
}

/// The world a predicted move goes through: the map and the snapshot's solid entities.
///
/// It is `cg_pmove`'s `trace` and `pointcontents`. It holds the module for the move, then gives it back.
///
/// ```swift
/// var world = ClientMovementWorld(game: consume self)
/// move.run(in: &world)
/// self = world.game
/// ```
struct ClientMovementWorld: MovementWorld, ~Copyable {
    /// The module, held for the move.
    var game: NativeClientGame

    /// The first error a trace met, which the move can't throw.
    var error: EngineError?

    /// Creates a world from the module.
    ///
    /// - Parameter game: The module.
    init(game: consuming NativeClientGame) { self.game = game }

    /// Returns where a box moving through the world stops (`CG_Trace`).
    ///
    /// - Parameters:
    ///   - start: The box's start.
    ///   - end: The box's end.
    ///   - box: The box around its origin.
    ///   - skipping: The entity that moves.
    ///   - mask: What stops the box.
    /// - Returns: The trace; on an error, a trace that reaches `end`.
    mutating func trace(
        from start: Vector3, to end: Vector3, box: Bounds, skipping: Int32, mask: ContentFlags
    ) -> GameTrace {
        do {
            return try game.gameTrace(from: start, to: end, box: box, skipping: skipping, mask: mask)
        } catch {
            self.error = self.error ?? error
            return GameTrace(TraceResult(reaching: end), entity: GameRules.noEntity)
        }
    }

    /// Returns what is at a point (`CG_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - skipping: The entity that moves.
    /// - Returns: The contents; on an error, none.
    mutating func contents(at point: Vector3, skipping: Int32) -> ContentFlags {
        do {
            return try game.pointContents(at: point, skipping: skipping)
        } catch {
            self.error = self.error ?? error
            return []
        }
    }
}

extension NativeClientGame {
    /// Runs a predicted move through the snapshot's world (`Pmove` with `cg_pmove`).
    ///
    /// - Parameter move: The move.
    /// - Throws: The first error a trace met.
    mutating func run(_ move: inout PlayerMove) throws(EngineError) {
        var world = ClientMovementWorld(game: consume self)
        move.run(in: &world)
        self = world.game
        if let error = world.error { throw error }
    }
}
