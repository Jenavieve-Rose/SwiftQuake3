// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_move.c (`AAS_PredictClientMovement`, `AAS_ClientMovementHitBBox`,
// `AAS_TestMovementPrediction`, `AAS_ClientMovementPrediction`)

public import Quake3Foundation

extension AASWorld {
    /// Predicts how a player moves from a point with a velocity and a command, frame by frame, until an event it
    /// should stop at (`AAS_PredictClientMovement`).
    ///
    /// The player falls, slides along what it hits, steps up steps no higher than ``AASSettings/maximumStep``, jumps
    /// when the command moves up on the ground, and crouches when it moves down by more than 300 units a second.
    /// The prediction stops at the first of `stopEvents` that happens, or after `maximumFrames` frames. Bots use it
    /// to see where a jump or walk ends and what it runs into; the reachability code uses it to test jumps.
    ///
    /// id's function left the box of ``AASStopEvents/hitBoundingBox`` unset; the port tests a box of zero size, at
    /// the origin, for it (``clientMovementHitBox(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:mins:maxs:visualize:engine:)``
    /// gives one).
    ///
    /// ```swift
    /// let move = world.predictClientMovement(
    ///     entity: -1, origin: start, presence: .normal, isOnGround: true, velocity: .zero,
    ///     commandMove: direction * 400, commandFrames: 1, maximumFrames: 2, frameTime: 0.1,
    ///     stopEvents: [.gap], stopArea: 0, visualize: false, engine: engine) ?? AASClientMove()
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The player's entity, which the traces through the areas ignore; below 0, entities are ignored
    ///     altogether.
    ///   - origin: Where the player starts.
    ///   - presence: The way the player is present at the start.
    ///   - isOnGround: Whether the player starts on the ground.
    ///   - velocity: The player's velocity at the start, in units a second.
    ///   - commandMove: The movement the player asks for, in units a second; its upward part jumps or crouches.
    ///   - commandFrames: The number of frames the command is applied for.
    ///   - maximumFrames: The most frames predicted.
    ///   - frameTime: The length of a frame in seconds; 0 or less means a tenth of a second.
    ///   - stopEvents: The events to stop at.
    ///   - stopArea: The area ``AASStopEvents/enterArea`` and ``AASStopEvents/hitGroundArea`` mean.
    ///   - visualize: Whether a trace that starts in solid prints a message, as id's debug view does; the port
    ///     draws no lines.
    ///   - engine: Where messages are printed, and what gives the world's contents and traces against entities.
    /// - Returns: Where the prediction ended, or `nil` when one frame needed more than 20 traces, where id's
    ///   function gave up with its result cleared.
    public func predictClientMovement(
        entity: Int32, origin: Vector3, presence: AASPresence, isOnGround: Bool, velocity: Vector3,
        commandMove: Vector3, commandFrames: Int32, maximumFrames: Int32, frameTime: Float,
        stopEvents: AASStopEvents, stopArea: Int32, visualize: Bool, engine: some BotLibraryImport
    ) -> AASClientMove? {
        var predictor = AASMovementPredictor(
            world: self, engine: engine, entity: entity, origin: origin, presence: presence, isOnGround: isOnGround,
            velocity: velocity, frameTime: frameTime)
        return predictor.run(
            commandMove: commandMove, commandFrames: commandFrames, maximumFrames: maximumFrames,
            stopEvents: stopEvents, stopArea: stopArea, box: (.zero, .zero), visualize: visualize)
    }

    /// Predicts how a player moves until its box touches another box (`AAS_ClientMovementHitBBox`).
    ///
    /// It is ``predictClientMovement(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:stopEvents:stopArea:visualize:engine:)``
    /// with only ``AASStopEvents/hitBoundingBox``. As in id's code, a trace that misses the box is still marked as
    /// having gone all the way, so the player passes through whatever else it hits.
    ///
    /// - Parameters:
    ///   - entity: The player's entity, which the traces ignore; below 0, entities are ignored altogether.
    ///   - origin: Where the player starts.
    ///   - presence: The way the player is present at the start.
    ///   - isOnGround: Whether the player starts on the ground.
    ///   - velocity: The player's velocity at the start, in units a second.
    ///   - commandMove: The movement the player asks for, in units a second.
    ///   - commandFrames: The number of frames the command is applied for.
    ///   - maximumFrames: The most frames predicted.
    ///   - frameTime: The length of a frame in seconds; 0 or less means a tenth of a second.
    ///   - mins: The other box's lower corner, in world coordinates.
    ///   - maxs: The other box's upper corner, in world coordinates.
    ///   - visualize: Whether a trace that starts in solid prints a message.
    ///   - engine: Where messages are printed, and what gives the world's contents and traces against entities.
    /// - Returns: Where the prediction ended, or `nil` when id's function gave up.
    public func clientMovementHitBox(
        entity: Int32, origin: Vector3, presence: AASPresence, isOnGround: Bool, velocity: Vector3,
        commandMove: Vector3, commandFrames: Int32, maximumFrames: Int32, frameTime: Float, mins: Vector3,
        maxs: Vector3, visualize: Bool, engine: some BotLibraryImport
    ) -> AASClientMove? {
        var predictor = AASMovementPredictor(
            world: self, engine: engine, entity: entity, origin: origin, presence: presence, isOnGround: isOnGround,
            velocity: velocity, frameTime: frameTime)
        return predictor.run(
            commandMove: commandMove, commandFrames: commandFrames, maximumFrames: maximumFrames,
            stopEvents: .hitBoundingBox, stopArea: 0, box: (mins, maxs), visualize: visualize)
    }

    /// Predicts a standing player's jump along a direction for 13 frames, as id's debug command did
    /// (`AAS_TestMovementPrediction`).
    ///
    /// The direction loses its upward part unless the player swims, and is scaled to 400 units a second with an
    /// upward 224; the prediction stops when the player lands, and prints `leave ground` if it left the ground, which
    /// can't happen with only that event asked for.
    ///
    /// - Parameters:
    ///   - entity: The player's entity, which the traces ignore.
    ///   - origin: Where the player starts.
    ///   - direction: The direction to jump in.
    ///   - engine: Where messages are printed, and what gives the world's contents.
    public func testMovementPrediction(
        entity: Int32, origin: Vector3, direction: Vector3, engine: some BotLibraryImport
    ) {
        var direction = direction
        if !isSwimming(origin, engine: engine) { direction.z = 0 }
        direction.normalize()
        var command = direction * 400
        command.z = 224
        let move =
            predictClientMovement(
                entity: entity, origin: origin, presence: .normal, isOnGround: true, velocity: .zero,
                commandMove: command, commandFrames: 13, maximumFrames: 13, frameTime: 0.1, stopEvents: .hitGround,
                stopArea: 0, visualize: true, engine: engine) ?? AASClientMove()
        if move.stopEvent.contains(.leaveGround) { engine.print(.message, "leave ground\n") }
    }
}
