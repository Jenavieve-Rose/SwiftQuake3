// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_move.c (`AAS_ClientMovementPrediction`)

import Quake3Foundation

/// The state of one movement prediction, frame by frame: the locals of `AAS_ClientMovementPrediction`.
///
/// ``AASWorld/predictClientMovement(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:stopEvents:stopArea:visualize:engine:)``
/// and ``AASWorld/clientMovementHitBox(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:mins:maxs:visualize:engine:)``
/// make one and ``run(commandMove:commandFrames:maximumFrames:stopEvents:stopArea:box:visualize:)`` it. The velocity
/// it moves with is kept in units a frame, as id's `frame_test_vel` is: scaled up to units a second for friction and
/// acceleration and back down after. Its events are in `AASMovementPredictor+Events.swift`.
///
/// ```swift
/// var predictor = AASMovementPredictor(
///     world: world, engine: engine, entity: -1, origin: start, presence: .normal, isOnGround: true,
///     velocity: .zero, frameTime: 0.1)
/// let move = predictor.run(
///     commandMove: push, commandFrames: 1, maximumFrames: 2, stopEvents: [.gap], stopArea: 0, box: (.zero, .zero),
///     visualize: false)
/// ```
struct AASMovementPredictor<Engine: BotLibraryImport> {
    /// The system the player moves through.
    let world: AASWorld

    /// The engine: messages, the world's contents and entities.
    let engine: Engine

    /// The player's entity, which the traces ignore (`entnum`).
    let entity: Int32

    /// The length of a frame in seconds (`frametime`).
    let frameTime: Float

    /// The player's origin (`org`).
    var position: Vector3

    /// The origin at the start of the frame (`lastorg`).
    var lastPosition = Vector3.zero

    /// The velocity of the frame, in units a frame (`frame_test_vel`).
    var frameVelocity: Vector3

    /// The part of the frame's movement still to trace (`left_test_vel`).
    var leftVelocity = Vector3.zero

    /// The way the player is present (`presencetype`).
    var presence: AASPresence

    /// A Boolean value that indicates whether the player is on the ground (`onground`).
    var isOnGround: Bool

    /// A Boolean value that indicates whether the player swims this frame (`swimming`).
    var isSwimming = false

    /// The frame the player last jumped in, or -1 (`jump_frame`).
    var jumpFrame: Int32 = -1

    /// The number of the frame being predicted (`n`).
    var frame: Int32 = 0

    /// The last trace through the areas (`trace`).
    var trace = AASTrace()

    /// Creates a prediction from the player's state at its start.
    ///
    /// The origin is raised a quarter unit and the velocity turned into units a frame, as id's function starts.
    ///
    /// - Parameters:
    ///   - world: The system the player moves through.
    ///   - engine: The engine.
    ///   - entity: The player's entity, which the traces ignore.
    ///   - origin: The player's origin.
    ///   - presence: The way the player is present.
    ///   - isOnGround: Whether the player is on the ground.
    ///   - velocity: The player's velocity in units a second.
    ///   - frameTime: The length of a frame in seconds; 0 or less means a tenth of a second.
    init(
        world: AASWorld, engine: Engine, entity: Int32, origin: Vector3, presence: AASPresence, isOnGround: Bool,
        velocity: Vector3, frameTime: Float
    ) {
        self.world = world
        self.engine = engine
        self.entity = entity
        let frameTime = frameTime <= 0 ? 0.1 : frameTime
        self.frameTime = frameTime
        position = origin
        position.z = Float(Double(position.z) + 0.25)
        frameVelocity = velocity * frameTime
        self.presence = presence
        self.isOnGround = isOnGround
    }

    /// Runs the prediction frame by frame until an event in `stopEvents` happens or the frames run out.
    ///
    /// Each frame applies gravity, friction on the ground or in liquid, and the command; then traces the frame's
    /// movement through the areas, sliding along what it hits and stepping up steps, at most 20 traces; then looks
    /// for liquid at the feet and for the ground.
    ///
    /// - Parameters:
    ///   - commandMove: The movement the player asks for, in units a second.
    ///   - commandFrames: The number of frames the command is applied for.
    ///   - maximumFrames: The most frames predicted.
    ///   - stopEvents: The events to stop at.
    ///   - stopArea: The area the area events mean.
    ///   - box: The box ``AASStopEvents/hitBoundingBox`` tests, in world coordinates.
    ///   - visualize: Whether a trace that starts in solid prints a message.
    /// - Returns: Where the prediction ended, or `nil` when a frame needed more than 20 traces.
    mutating func run(
        commandMove: Vector3, commandFrames: Int32, maximumFrames: Int32, stopEvents: AASStopEvents, stopArea: Int32,
        box: (mins: Vector3, maxs: Vector3), visualize: Bool
    ) -> AASClientMove? {
        let settings = world.settings
        while frame < maximumFrames {
            isSwimming = world.isSwimming(position, engine: engine)
            let gravity = isSwimming ? settings.waterGravity : settings.gravity
            frameVelocity.z = Float(Double(frameVelocity.z) - Double(gravity) * 0.1 * Double(frameTime))
            if isOnGround || isSwimming {
                // id's code has the two frictions the wrong way round; so does the port.
                let friction = isSwimming ? settings.friction : settings.waterFriction
                frameVelocity = frameVelocity * (1 / frameTime)
                AASWorld.applyFriction(
                    &frameVelocity, friction: friction, stopSpeed: settings.stopSpeed, frameTime: frameTime)
                frameVelocity = frameVelocity * frameTime
            }
            let isCrouching = frame < commandFrames && applyCommand(commandMove, gravity: gravity)
            if isCrouching {
                presence = .crouch
            } else if presence == .crouch, world.presence(at: position, engine: engine).contains(.normal) {
                presence = .normal
            }
            lastPosition = position
            leftVelocity = frameVelocity
            var traces = 0
            repeat {
                let end = position + leftVelocity
                trace = world.traceClientBox(
                    from: position, to: end, presence: presence, passEntity: entity, engine: engine)
                if visualize, trace.startsInSolid { engine.print(.message, "PredictMovement: start solid\n") }
                if let move = areaEvent(stopEvents, stopArea: stopArea) { return move }
                if stopEvents.contains(.hitBoundingBox), let move = boxEvent(box) { return move }
                position = trace.endPosition
                if trace.fraction < 1, let move = collide(end: end, stopEvents: stopEvents, stopArea: stopArea) {
                    return move
                }
                traces += 1
                if traces > 20 { return nil }
            } while trace.fraction < 1
            if frameVelocity.z <= 10, let move = liquidEvent(stopEvents) { return move }
            if let move = groundEvent(stopEvents) { return move }
            frame += 1
        }
        var move = stopped(at: position, area: area(at: position), event: [], keepsTrace: false)
        move.velocity = frameVelocity * (1 / frameTime)
        return move
    }

    /// Applies the command to the frame's velocity, and gives whether it makes the player crouch.
    ///
    /// On the ground, a command down by more than 300 crouches, and one up by more than 1 jumps unless the player
    /// swims: its velocity up becomes the jump's for a frame, less a frame of gravity, plus 5. The command's
    /// direction, flat unless the player swims, accelerates the player up to the walking, crouching or swimming
    /// speed with the ground's, air's or water's acceleration.
    ///
    /// - Parameters:
    ///   - command: The movement asked for, in units a second.
    ///   - gravity: This frame's gravity.
    /// - Returns: Whether the player crouches this frame.
    private mutating func applyCommand(_ command: Vector3, gravity: Float) -> Bool {
        let settings = world.settings
        var isCrouching = false
        var maximum = settings.maximumWalkVelocity
        var acceleration = settings.airAcceleration
        var direction = command
        if isOnGround {
            if command.z < -300 {
                isCrouching = true
                maximum = settings.maximumCrouchVelocity
            }
            if !isSwimming, command.z > 1 {
                let jump = settings.jumpVelocity * frameTime
                frameVelocity.z = Float(Double(jump) - Double(gravity) * 0.1 * Double(frameTime) + 5)
                jumpFrame = frame
                acceleration = settings.airAcceleration
            } else {
                acceleration = settings.walkAcceleration
            }
        }
        if isSwimming {
            maximum = settings.maximumSwimVelocity
            acceleration = settings.swimAcceleration
        } else {
            direction.z = 0
        }
        var speed = direction.normalize()
        if speed > maximum { speed = maximum }
        frameVelocity = frameVelocity * (1 / frameTime)
        AASWorld.accelerate(
            &frameVelocity, frameTime: frameTime, direction: direction, speed: speed, acceleration: acceleration)
        frameVelocity = frameVelocity * frameTime
        return isCrouching
    }
}
