// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

extension GoalReplay {
    /// Runs a step that walks bots between level items (`goalmove`), the one verb left after the others.
    ///
    /// - Parameter step: The step.
    /// - Throws: The library's error from a frame.
    mutating func runMovementStep(_ step: ReferenceTrace.Step) throws {
        guard step.verb == "goalmove" else { return }
        draws = AASDraws(seed: IntelligenceReplay.integer(step.field(2)))
        let walk = Walk(
            handle: IntelligenceReplay.integer(step.field(0)), client: IntelligenceReplay.integer(step.field(1)),
            frames: Int(IntelligenceReplay.integer(step.field(4))), time: IntelligenceReplay.float(step.field(5)))
        try self.walk(walk, runs: Int(IntelligenceReplay.integer(step.field(3))))
    }

    /// The fixed parts of a `goalmove` step.
    ///
    /// ```swift
    /// try replay.walk(GoalReplay.Walk(handle: 1, client: 1, frames: 80, time: 10.2), runs: 24)
    /// ```
    struct Walk {
        /// The bots' move state.
        var handle: Int32

        /// The client, and entity, the bot is.
        var client: Int32

        /// The most frames of a run.
        var frames: Int

        /// The library's time before the first frame, in seconds.
        var time: Float
    }

    /// Walks a bot between drawn level items, writing each frame's move and what the library finds there, as the
    /// harness's `Walk` does.
    ///
    /// A run starts at a drawn item's goal origin and goes for the goal of a drawn item's name, with a drawn yaw.
    /// Each frame of 0.1 seconds starts a library frame, sets the move state up, moves toward the goal and reads the
    /// bot's input; the bot then moves by one step of `AAS_PredictClientMovement` with that input. A run ends when
    /// the bot touches its goal or the move fails.
    ///
    /// - Parameters:
    ///   - walk: The move state, client, frames and starting time.
    ///   - runs: How many runs.
    /// - Throws: The library's error from a frame.
    mutating func walk(_ walk: Walk, runs: Int) throws {
        let starts = starts
        let information = library.goals.items?.items ?? []
        var time = walk.time
        for _ in 0..<(starts.isEmpty ? 0 : runs) {
            var origin = starts[draws.choice(starts.count)].goalOrigin
            let end = starts[draws.choice(starts.count)]
            var goal = BotGoal()
            let number = library.levelItemGoal(after: -1, named: information[Int(end.itemInfo)].name, into: &goal)
            var view = Vector3(0, Float(draws.choice(360)), 0)
            var velocity = Vector3.zero
            write("goal", result: number, goal: goal)
            guard number >= 0 else { continue }
            library.resetMoveState(walk.handle, world: engine)
            library.actions.resetInput(of: walk.client)
            for frame in 0..<walk.frames {
                time += 0.1
                _ = try library.startFrame(time: time, world: engine)
                var initial = BotInitialMove()
                initial.origin = origin
                initial.velocity = velocity
                initial.viewOffset = Vector3(0, 0, 26)
                initial.entity = walk.client
                initial.client = walk.client
                initial.thinkTime = 0.1
                initial.presence = AASPresence.normal.rawValue
                initial.viewAngles = view
                library.initializeMoveState(walk.handle, initial, world: engine)
                let result = library.moveToGoal(walk.handle, goal: goal, travelFlags: .default, world: engine)
                let input = library.actions.input(of: walk.client, thinkTime: 0.1)
                library.actions.resetInput(of: walk.client)
                writeMove(frame, origin: origin, velocity: velocity, result: result, input: input)
                let isTouching = library.isTouchingGoal(origin, goal, world: engine)
                let area = library.reachabilityArea(at: origin, client: walk.client, world: engine)
                let isOnGround = library.navigation.isOnGround(
                    origin, presence: .normal, passEntity: walk.client, engine: engine)
                write("where", isTouching ? "1" : "0", String(area), isOnGround ? "1" : "0")
                if frame % 4 == 0 { writeTargets(walk.handle, origin: origin, area: area, goal: goal) }
                if isTouching || result.isFailure { break }
                var command = input.direction * input.speed
                let presence: AASPresence = input.actions.contains(.crouch) ? .crouch : .normal
                if input.actions.contains(.jump) { command.z = 400 }
                let move = library.navigation.predictClientMovement(
                    entity: walk.client, origin: origin, presence: presence,
                    isOnGround: library.navigation.isOnGround(
                        origin, presence: presence, passEntity: walk.client, engine: engine),
                    velocity: velocity, commandMove: command, commandFrames: 1, maximumFrames: 1, frameTime: 0.1,
                    stopEvents: [], stopArea: 0, visualize: false, engine: engine)
                if let move { (origin, velocity) = (move.endPosition, move.velocity) }
                if !result.flags.isDisjoint(with: [.movementView, .swimView, .movementViewSet]) {
                    view = result.idealViewAngles
                }
            }
        }
    }

    /// Writes a frame's `move` row: the bot's origin and velocity, every field of the move result, then every field
    /// of the bot's input.
    ///
    /// - Parameters:
    ///   - frame: The frame's number in its run, from 0.
    ///   - origin: The bot's origin before the frame's move.
    ///   - velocity: The bot's velocity then.
    ///   - result: The move result.
    ///   - input: The bot's input.
    private mutating func writeMove(
        _ frame: Int, origin: Vector3, velocity: Vector3, result: BotMoveResult, input: BotInput
    ) {
        let numbers = [
            result.isFailure ? 1 : 0, result.type.rawValue, result.isBlocked ? 1 : 0, result.blockingEntity,
            result.travelType, result.flags.rawValue, result.weapon,
        ]
        write(
            "move", String(frame), origin.spacedBits, velocity.spacedBits,
            numbers.map { String($0) }.joined(separator: " "), result.movementDirection.spacedBits,
            result.idealViewAngles.spacedBits, [input.thinkTime].spacedBits, input.direction.spacedBits,
            [input.speed].spacedBits, input.viewAngles.spacedBits, "\(input.actions.rawValue) \(input.weapon)")
    }

    /// Writes the movement's view target 300 units ahead and the first visible point on the route to the goal
    /// (`BotMovementViewTarget`, `BotPredictVisiblePosition`), each with whether it was found.
    ///
    /// - Parameters:
    ///   - handle: The bot's move state.
    ///   - origin: The bot's origin.
    ///   - area: The bot's reachability area.
    ///   - goal: The goal.
    private mutating func writeTargets(_ handle: Int32, origin: Vector3, area: Int32, goal: BotGoal) {
        var target = Vector3.zero
        let found = library.movementViewTarget(
            handle, goal: goal, travelFlags: .default, lookAhead: 300, target: &target, world: engine)
        let visible = library.predictVisiblePosition(
            origin: origin, area: area, goal: goal, travelFlags: .default, world: engine)
        write(
            "viewtarget", found ? "1" : "0", target.spacedBits, "visible", visible == nil ? "0" : "1",
            (visible ?? .zero).spacedBits)
    }
}
