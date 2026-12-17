// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

extension AASReplay {
    /// Runs one of the movement verbs of `Reference/id/bots_movement.c`, writing the rows the C file writes; other
    /// verbs write nothing.
    ///
    /// Each verb draws its starts with an ``AASMovementDraws`` of its seed, in the C file's order, and writes floats
    /// as their bits.
    ///
    /// - Parameter step: The step: `aassettings`, or `aaspredict`, `aashitbox`, `aasjumps`, `aasground` or
    ///   `aasphysics` with a seed and a count.
    mutating func runMovement(_ step: ReferenceTrace.Step) {
        if step.verb == "aassettings" {
            write(["settings", Self.values(of: world.settings).spacedBits])
            return
        }
        guard step.fields.count > 1 else { return }
        var draws = AASMovementDraws(seed: Int32(truncatingIfNeeded: step.number(0)))
        for _ in 0..<step.number(1) {
            switch step.verb {
            case "aaspredict": predict(&draws)
            case "aashitbox": hitBox(&draws)
            case "aasjumps": if !jump(&draws) { return }
            case "aasground": ground(&draws)
            case "aasphysics": physics(&draws)
            default: return
            }
        }
    }

    /// Returns every setting in the order of id's `aas_settings_t`, the gravity's direction first.
    ///
    /// - Parameter settings: The settings.
    /// - Returns: The 39 numbers.
    static func values(of settings: AASSettings) -> [Float] {
        let s = settings
        return [
            s.gravityDirection.x, s.gravityDirection.y, s.gravityDirection.z, s.friction, s.stopSpeed, s.gravity,
            s.waterFriction, s.waterGravity, s.maximumVelocity, s.maximumWalkVelocity, s.maximumCrouchVelocity,
            s.maximumSwimVelocity, s.walkAcceleration, s.airAcceleration, s.swimAcceleration, s.maximumStep,
            s.maximumSteepness, s.maximumWaterJump, s.maximumBarrier, s.jumpVelocity, s.fallDelta5, s.fallDelta10,
            s.waterJumpTime, s.teleportTime, s.barrierJumpTime, s.startCrouchTime, s.startGrappleTime,
            s.startWalkOffLedgeTime, s.startJumpTime, s.rocketJumpTime, s.bfgJumpTime, s.jumpPadTime,
            s.airControlledJumpPadTime, s.funcBobTime, s.startElevatorTime, s.fallDamage5Time, s.fallDamage10Time,
            s.maximumFallHeight, s.maximumJumpFallHeight,
        ]
    }

    /// Returns the fields of a prediction's row: its result, then every field of id's `aas_clientmove_t`.
    ///
    /// - Parameters:
    ///   - label: The row's first field.
    ///   - move: The prediction, or `nil` where id's function returned false with its result cleared.
    /// - Returns: The row.
    static func row(_ label: String, _ move: AASClientMove?) -> [String] {
        let found = move ?? AASClientMove()
        return [
            label, move == nil ? "0" : "1", found.endPosition.spacedBits, String(found.endArea),
            found.velocity.spacedBits,
        ] + fields(of: found.trace) + [
            String(found.presence.rawValue), String(found.stopEvent.rawValue), String(found.endContents),
            [found.time].spacedBits, String(found.frames),
        ]
    }

    /// Returns a trace's fields as the C file's `WriteTraceFields` writes them.
    ///
    /// - Parameter trace: The trace.
    /// - Returns: Whether it started in solid, its fraction, end, entity, last area, area and plane.
    static func fields(of trace: AASTrace) -> [String] {
        [
            trace.startsInSolid ? "1" : "0", [trace.fraction].spacedBits, trace.endPosition.spacedBits,
            String(trace.entity), String(trace.lastArea), String(trace.area), String(trace.plane),
        ]
    }

    /// Writes one `AAS_PredictClientMovement` from a drawn start, velocity, command and stop events.
    ///
    /// - Parameter draws: The verb's draws.
    private mutating func predict(_ draws: inout AASMovementDraws) {
        let frameTimes: [Float] = [0.1, 0.05, 0.025, 0]
        let liquids: AASStopEvents = [.enterWater, .enterSlime, .enterLava, .hitGroundDamage]
        let events: [AASStopEvents] = [
            [], liquids.union([.hitGround, .touchJumpPad, .touchTeleporter]), liquids.union(.gap),
            [.enterArea, .hitGroundArea], [.touchJumpPad, .touchTeleporter, .touchClusterPortal], .leaveGround,
            .hitGroundDamage,
        ]
        let origin = draws.start(in: world)
        var velocity = draws.vector(scale: 320)
        if draws.choice(3) == 0 { velocity = .zero }
        let presence: AASPresence = draws.choice(4) != 0 ? .normal : .crouch
        let isOnGround = draws.choice(2) != 0
        var command = draws.vector(scale: 400)
        command.z = 0
        switch draws.choice(5) {
        case 1: command.z = 224
        case 2: command.z = -400
        case 3: command.z = draws.signed() * 100
        case 4: command = .zero
        default: break
        }
        let commandFrames = Int32(draws.choice(5))
        let maximumFrames = Int32(1 + draws.choice(40))
        let frameTime = frameTimes[draws.choice(4)]
        let kind = draws.choice(8)
        let stopEvents =
            kind == 7
            ? AASStopEvents(rawValue: draws.raw() & (0x1FFF & ~AASStopEvents.hitBoundingBox.rawValue))
            : events[kind]
        var stopArea: Int32 = 0
        if draws.choice(2) != 0 { stopArea = world.areaNumber(at: draws.start(in: world), engine: engine) }
        let entity: Int32 = draws.choice(8) != 0 ? -1 : 0
        let visualize = draws.choice(16) == 0
        let move = world.predictClientMovement(
            entity: entity, origin: origin, presence: presence, isOnGround: isOnGround, velocity: velocity,
            commandMove: command, commandFrames: commandFrames, maximumFrames: maximumFrames, frameTime: frameTime,
            stopEvents: stopEvents, stopArea: stopArea, visualize: visualize, engine: engine)
        write(Self.row("predict", move))
    }

    /// Writes one `AAS_ClientMovementHitBBox` against a drawn box near a drawn start.
    ///
    /// - Parameter draws: The verb's draws.
    private mutating func hitBox(_ draws: inout AASMovementDraws) {
        let origin = draws.start(in: world)
        let velocity = draws.vector(scale: 320)
        var command = draws.vector(scale: 400)
        command.z = draws.choice(2) != 0 ? 224 : 0
        var centre = origin
        centre.x += draws.signed() * 256
        centre.y += draws.signed() * 256
        centre.z += draws.signed() * 64
        let size = 8 + draws.unit() * 32
        let isOnGround = draws.choice(2) != 0
        let commandFrames = Int32(1 + draws.choice(10))
        let maximumFrames = Int32(1 + draws.choice(20))
        let move = world.clientMovementHitBox(
            entity: -1, origin: origin, presence: .normal, isOnGround: isOnGround, velocity: velocity,
            commandMove: command, commandFrames: commandFrames, maximumFrames: maximumFrames, frameTime: 0.1,
            mins: centre - size, maxs: centre + size, visualize: false, engine: engine)
        write(Self.row("hitbox", move))
    }

    /// Writes a drawn reachability's run start, weapon-jump speeds and the speeds across of four jumps; returns
    /// `false` when the file has no reachability to draw.
    ///
    /// - Parameter draws: The verb's draws.
    /// - Returns: Whether a row was written.
    private mutating func jump(_ draws: inout AASMovementDraws) -> Bool {
        let reachabilities = world.file.reachabilities
        guard reachabilities.count > 1 else { return false }
        let number = 1 + draws.choice(reachabilities.count - 1)
        let reach = reachabilities[number]
        let runStart = world.jumpRunStart(for: reach, engine: engine)
        let rocket = world.rocketJumpZVelocity(reach.start, engine: engine)
        let bfg = world.bfgJumpZVelocity(reach.start, engine: engine)
        var row = ["jump", String(number), runStart.spacedBits, [rocket].spacedBits, [bfg].spacedBits]
        for speed in [0, world.settings.jumpVelocity, rocket] {
            row.append(Self.field(world.horizontalVelocityForJump(speed, from: reach.start, to: reach.end)))
        }
        var end = reach.end
        end.z += draws.signed() * 128
        let speed = draws.unit() * 600
        row.append(Self.field(world.horizontalVelocityForJump(speed, from: reach.start, to: end)))
        write(row)
        return true
    }

    /// Returns a jump's field: whether it can make it, a space, and the speed's bits.
    ///
    /// - Parameter jump: The result of ``AASWorld/horizontalVelocityForJump(_:from:to:)``.
    /// - Returns: The field.
    private static func field(_ jump: (isPossible: Bool, velocity: Float)) -> String {
        "\(jump.isPossible ? 1 : 0) \([jump.velocity].spacedBits)"
    }

    /// Writes the floor under a drawn start, whether a player there is on the ground, swims or is against a
    /// ladder, and the direction of drawn mover angles.
    ///
    /// - Parameter draws: The verb's draws.
    private mutating func ground(_ draws: inout AASMovementDraws) {
        let origin = draws.start(in: world)
        let isItem = draws.choice(2) != 0
        let presence: AASPresence = draws.choice(2) != 0 ? .normal : .crouch
        var angles = Vector3.zero
        switch draws.choice(4) {
        case 0: angles = Vector3(0, -1, 0)
        case 1: angles = Vector3(0, -2, 0)
        default:
            angles.x = draws.signed() * 90
            angles.y = draws.unit() * 360
        }
        var dropped = origin
        let box = isItem ? (Vector3(-15, -15, -15), Vector3(15, 15, 15)) : (Vector3(-15, -15, -24), Vector3(15, 15, 32))
        let isDropped = world.dropToFloor(&dropped, mins: box.0, maxs: box.1, engine: engine)
        let isOnGround = world.isOnGround(origin, presence: presence, passEntity: -1, engine: engine)
        let direction = AASWorld.moveDirection(for: angles)
        let flags = [
            isDropped, isOnGround, world.isSwimming(origin, engine: engine),
            world.isAgainstLadder(origin, engine: engine),
        ].map { $0 ? "1" : "0" }
        write(["ground", flags[0], dropped.spacedBits] + flags.dropFirst() + [direction.spacedBits])
    }

    /// Writes a drawn acceleration, friction and clip of a move against a box.
    ///
    /// - Parameter draws: The verb's draws.
    private mutating func physics(_ draws: inout AASMovementDraws) {
        var velocity = draws.vector(scale: 400)
        var direction = draws.vector(scale: 1)
        direction.normalize()
        let speed = draws.unit() * 400
        let acceleration = draws.unit() * 12
        let frameTime = Float(0.01 + Double(draws.unit()) * 0.1)
        AASWorld.accelerate(
            &velocity, frameTime: frameTime, direction: direction, speed: speed, acceleration: acceleration)
        let accelerated = velocity
        let friction = draws.unit() * 8
        let stopSpeed = draws.unit() * 200
        AASWorld.applyFriction(&velocity, friction: friction, stopSpeed: stopSpeed, frameTime: frameTime)
        let start = draws.vector(scale: 256)
        let end = draws.vector(scale: 256)
        let centre = draws.vector(scale: 128)
        let size = draws.unit() * 64
        let presence: AASPresence = draws.choice(2) != 0 ? .normal : .crouch
        var trace = AASTrace.cleared
        let isHit = world.clipToBox(
            &trace, from: start, to: end, presence: presence, mins: centre - size, maxs: centre + size,
            engine: engine)
        write(
            ["physics", accelerated.spacedBits, velocity.spacedBits, isHit ? "1" : "0"] + Self.fields(of: trace))
    }
}
