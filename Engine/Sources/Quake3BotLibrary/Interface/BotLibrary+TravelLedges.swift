// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotTravel_WalkOffLedge`, `BotAirControl`, `BotFinishTravel_WalkOffLedge`,
// `BotTravel_Jump`, `BotFinishTravel_Jump`, `BotTravel_Ladder`, `BotTravel_Teleport`)

import Quake3Foundation

extension BotLibrary {
    /// Walks off a ledge at the speed that lands on the reachability's end (`BotTravel_WalkOffLedge`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelWalkOffLedge(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        var toStart = reachability.start - state.origin
        _ = toStart.normalize()
        checkBlocked(state, direction: toStart, checksBottom: true, result: &result, world: world)
        let span = reachability.end - reachability.start
        let reachDistance = Self.length(Vector3(span.x, span.y, 0))
        var (direction, distance) = Self.horizontal(reachability.start - state.origin)
        var speed: Float = 400
        if distance < 48 {
            direction = Self.horizontal(reachability.end - state.origin).direction
            if reachDistance < 20 {
                speed = 100
            } else {
                let jump = navigation.horizontalVelocityForJump(0, from: reachability.start, to: reachability.end)
                speed = jump.isPossible ? jump.velocity : 400
            }
        } else if reachDistance < 20 {
            if distance > 64 { distance = 64 }
            speed = 400 - (256 - 4 * distance)
        }
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: direction, speed: speed)
        result.movementDirection = direction
        return result
    }

    /// Returns the direction and speed that steer a falling bot onto a goal's height, or `nil` when its flight
    /// won't come down to it within 5 seconds (`BotAirControl`).
    ///
    /// The flight is stepped a tenth of a second at a time under the `sv_gravity` variable.
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - velocity: The bot's velocity.
    ///   - goal: The point to land on.
    /// - Returns: The direction and speed, or `nil`, where id gave zero and 400.
    func airControl(_ origin: Vector3, velocity: Vector3, goal: Vector3) -> (direction: Vector3, speed: Float)? {
        var point = origin
        var step = Vector3(
            Float(Double(velocity.x) * 0.1), Float(Double(velocity.y) * 0.1), Float(Double(velocity.z) * 0.1))
        let gravity = Double(variables.value(of: "sv_gravity"))
        for _ in 0..<50 {
            step.z = Float(Double(step.z) - gravity * 0.01)
            guard step.z < 0 && point.z + step.z < goal.z else {
                point += step
                continue
            }
            step *= (goal.z - point.z) / step.z
            point += step
            var direction = goal - point
            var distance = direction.normalize()
            if distance > 32 { distance = 32 }
            return (direction, 400 - (400 - 13 * distance))
        }
        return nil
    }

    /// Steers a bot falling off a ledge onto the reachability's end (`BotFinishTravel_WalkOffLedge`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func finishWalkOffLedge(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        let toEnd = reachability.end - state.origin
        checkBlocked(state, direction: toEnd, checksBottom: true, result: &result, world: world)
        let (heading, distance) = Self.horizontal(toEnd)
        let target = distance > 16 ? reachability.end + heading * 16 : reachability.end
        let control =
            airControl(state.origin, velocity: state.velocity, goal: target)
            ?? (Self.horizontal(toEnd).direction, 400)
        actions.move(client: state.client, direction: control.direction, speed: control.speed)
        result.movementDirection = control.direction
        return result
    }

    /// Runs up to a jump and jumps it (`BotTravel_Jump`, the version id compiled).
    ///
    /// The run starts up to 80 units back from the reachability's start, as far as the area goes; the bot jumps
    /// within 24 units of the start, or later within 32.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for areas.
    /// - Returns: The move result.
    mutating func travelJump(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        var runStart = navigation.jumpRunStart(for: reachability, engine: world)
        var direction = Self.horizontal(runStart - reachability.start).direction
        var start = reachability.start
        start.z += 1
        runStart = reachability.start + direction * 80
        var back: Float = 0
        while back < 80 {
            var end = start + direction * (back + 10)
            end.z += 1
            if navigation.areaNumber(at: end, engine: world) != state.reachabilityArea { break }
            back += 10
        }
        if back < 80 { runStart = reachability.start + direction * back }
        let (toStart, startDistance) = Self.horizontal(state.origin - reachability.start)
        var (toRun, runDistance) = Self.horizontal(state.origin - runStart)
        let dot = toStart.x * toRun.x + toStart.y * toRun.y + toStart.z * toRun.z
        if Double(dot) < -0.8 || runDistance < 5 {
            direction = Self.horizontal(reachability.end - state.origin).direction
            if startDistance < 24 {
                actions.jump(client: state.client)
            } else if startDistance < 32 {
                actions.delayedJump(client: state.client)
            }
            actions.move(client: state.client, direction: direction, speed: 600)
            state.jumpReachability = state.lastReachability
        } else {
            direction = Self.horizontal(runStart - state.origin).direction
            if runDistance > 80 { runDistance = 80 }
            actions.move(client: state.client, direction: direction, speed: 400 - (400 - 5 * runDistance))
        }
        result.movementDirection = direction
        return result
    }

    /// Steers a jumping bot to the reachability's end (`BotFinishTravel_Jump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    /// - Returns: The move result.
    mutating func finishJump(_ state: inout BotMoveState, _ reachability: AASReachability) -> BotMoveResult {
        var result = BotMoveResult()
        guard state.jumpReachability != 0 else { return result }
        let (direction, distance) = Self.horizontal(reachability.end - state.origin)
        let span = Self.horizontal(reachability.end - reachability.start).direction
        let dot = direction.x * span.x + direction.y * span.y + direction.z * span.z
        if dot < -0.5 && distance < 24 { return result }
        actions.move(client: state.client, direction: direction, speed: 800)
        result.movementDirection = direction
        return result
    }

    /// Climbs a ladder, looking up or down it (`BotTravel_Ladder`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    /// - Returns: The move result.
    mutating func travelLadder(_ state: inout BotMoveState, _ reachability: AASReachability) -> BotMoveResult {
        var result = BotMoveResult()
        var direction = reachability.end - state.origin
        _ = direction.normalize()
        result.idealViewAngles = Self.viewAngles(Vector3(direction.x, direction.y, 3 * direction.z))
        actions.move(client: state.client, direction: .zero, speed: 0)
        actions.moveForward(client: state.client)
        result.flags.insert(.movementView)
        result.movementDirection = direction
        return result
    }

    /// Walks or swims into a teleporter, unless the bot was just teleported (`BotTravel_Teleport`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelTeleport(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        guard !state.flags.contains(.teleported) else { return result }
        var direction = reachability.start - state.origin
        if !state.flags.contains(.swimming) { direction.z = 0 }
        let distance = direction.normalize()
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: direction, speed: distance < 30 ? 200 : 400)
        if state.flags.contains(.swimming) { result.flags.insert(.swimView) }
        result.movementDirection = direction
        return result
    }
}
