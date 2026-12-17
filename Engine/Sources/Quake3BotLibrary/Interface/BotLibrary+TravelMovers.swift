// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotTravel_Elevator`, `BotFinishTravel_Elevator`, `BotTravel_FuncBobbing`,
// `BotFinishTravel_FuncBobbing`)

import Quake3Foundation

extension BotLibrary {
    /// Walks towards a reachability's end while on its mover, jumping onto the top when it is level.
    ///
    /// The shared first half of `BotTravel_Elevator` and `BotTravel_FuncBobbing`: at the top the bot heads for
    /// the end; otherwise it keeps to the mover's middle.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - isAtTop: Whether the mover has arrived.
    ///   - result: The move result.
    ///   - world: The world, for traces.
    private mutating func rideMover(
        _ state: inout BotMoveState, _ reachability: AASReachability, isAtTop: Bool, result: inout BotMoveResult,
        world: some BotLibraryImport
    ) {
        if isAtTop {
            let direction = Self.horizontal(reachability.end - state.origin).direction
            if !checkBarrierJump(&state, direction: direction, speed: 100, world: world) {
                actions.move(client: state.client, direction: direction, speed: 400)
            }
            result.movementDirection = direction
        } else {
            var (direction, distance) = Self.horizontal(moverBottomCenter(reachability, world: world) - state.origin)
            if distance > 10 {
                if distance > 100 { distance = 100 }
                actions.move(client: state.client, direction: direction, speed: 400 - (400 - 4 * distance))
                result.movementDirection = direction
            }
        }
    }

    /// Walks onto a mover's reachability end once close, or waits by the start when the mover isn't there.
    ///
    /// The shared second half of `BotTravel_Elevator` and `BotTravel_FuncBobbing`.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - isAway: Whether the mover is away, so the bot waits.
    ///   - waiting: The result type while waiting.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    private mutating func approachMover(
        _ state: inout BotMoveState, _ reachability: AASReachability, isAway: (inout BotLibrary) -> Bool,
        waiting: BotMoveResultType, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        let swimming = state.flags.contains(.swimming)
        let toEnd = reachability.end - state.origin
        var distance = Self.length(toEnd)
        if distance < 64 {
            if distance > 60 { distance = 60 }
            let speed = 360 - (360 - 6 * distance)
            if swimming || !checkBarrierJump(&state, direction: toEnd, speed: 50, world: world) {
                if speed > 5 { actions.move(client: state.client, direction: toEnd, speed: speed) }
            }
            result.movementDirection = toEnd
            if swimming { result.flags.insert(.swimView) }
            state.reachabilityTime = 0
            return result
        }
        var toStart = reachability.start - state.origin
        if !swimming { toStart.z = 0 }
        let startDistance = toStart.normalize()
        if isAway(&self) {
            checkBlocked(state, direction: toStart, checksBottom: false, result: &result, world: world)
            let speed = 360 - (360 - 6 * min(startDistance, 60))
            if !swimming && !checkBarrierJump(&state, direction: toStart, speed: 50, world: world) {
                if speed > 5 { actions.move(client: state.client, direction: toStart, speed: speed) }
            }
            result.movementDirection = toStart
            if swimming { result.flags.insert(.swimView) }
            result.type = waiting
            result.flags.insert(.waiting)
            return result
        }
        var toCenter = moverBottomCenter(reachability, world: world) - state.origin
        if !swimming { toCenter.z = 0 }
        let centerDistance = toCenter.normalize()
        let dot = toStart.x * toCenter.x + toStart.y * toCenter.y + toStart.z * toCenter.z
        let (direction, chosen) =
            startDistance < 20 || centerDistance < startDistance || dot < 0
            ? (toCenter, centerDistance) : (toStart, startDistance)
        checkBlocked(state, direction: direction, checksBottom: false, result: &result, world: world)
        let speed = 400 - (400 - 6 * min(chosen, 60))
        if !swimming && !checkBarrierJump(&state, direction: direction, speed: 50, world: world) {
            actions.move(client: state.client, direction: direction, speed: speed)
        }
        result.movementDirection = direction
        if swimming { result.flags.insert(.swimView) }
        return result
    }

    /// Rides an elevator: waits for it, steps on, and steps off at the top (`BotTravel_Elevator`).
    ///
    /// On the elevator the top is reached when the bot is, as whole units, within a barrier's height of the
    /// end (id's `abs` truncates the difference to an integer).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces and movers.
    /// - Returns: The move result.
    mutating func travelElevator(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        guard isOnMover(state.origin, entity: state.entity, reachability, world: world) else {
            return approachMover(
                &state, reachability, isAway: { !$0.isMoverDown(reachability, world: world) }, waiting: .elevatorUp,
                world: world)
        }
        var result = BotMoveResult()
        let height = abs(AASWorld.truncatedInt32(state.origin.z - reachability.end.z))
        rideMover(&state, reachability, isAtTop: Float(height) < maximumBarrier, result: &result, world: world)
        return result
    }

    /// Steps off an elevator towards whichever of its bottom or top is nearer in height
    /// (`BotFinishTravel_Elevator`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for movers.
    /// - Returns: The move result.
    mutating func finishElevator(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var bottom = moverBottomCenter(reachability, world: world) - state.origin
        var top = reachability.end - state.origin
        if abs(bottom.z) < abs(top.z) {
            _ = bottom.normalize()
            actions.move(client: state.client, direction: bottom, speed: 300)
        } else {
            _ = top.normalize()
            actions.move(client: state.client, direction: top, speed: 300)
        }
        return BotMoveResult()
    }

    /// Rides a bobbing platform: waits for it at its start, steps on, and steps off at its end
    /// (`BotTravel_FuncBobbing`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces and movers.
    /// - Returns: The move result.
    mutating func travelBobbing(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        let bob = bobbingEnds(reachability, world: world)
        guard isOnMover(state.origin, entity: state.entity, reachability, world: world) else {
            return approachMover(
                &state, reachability, isAway: { _ in Self.length(bob.origin - bob.start) > 16 },
                waiting: .waitingForBobbing, world: world)
        }
        var result = BotMoveResult()
        rideMover(&state, reachability, isAtTop: Self.length(bob.origin - bob.end) < 24, result: &result, world: world)
        return result
    }

    /// Steps off a bobbing platform at its end, or keeps to its middle (`BotFinishTravel_FuncBobbing`).
    ///
    /// At the end id moves along the platform's offset from its end rather than towards the reachability's
    /// end, which it computed and dropped; that is kept.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for movers.
    /// - Returns: The move result.
    mutating func finishBobbing(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        let bob = bobbingEnds(reachability, world: world)
        let offset = bob.origin - bob.end
        let swimming = state.flags.contains(.swimming)
        if Self.length(offset) < 16 {
            var toEnd = reachability.end - state.origin
            if !swimming { toEnd.z = 0 }
            let speed = 360 - (360 - 6 * min(toEnd.normalize(), 60))
            if speed > 5 { actions.move(client: state.client, direction: offset, speed: speed) }
            result.movementDirection = offset
            if swimming { result.flags.insert(.swimView) }
        } else {
            var toCenter = moverBottomCenter(reachability, world: world) - state.origin
            if !swimming { toCenter.z = 0 }
            var distance = toCenter.normalize()
            if distance > 5 {
                if distance > 100 { distance = 100 }
                actions.move(client: state.client, direction: toCenter, speed: 400 - (400 - 4 * distance))
                result.movementDirection = toCenter
            }
        }
        return result
    }
}
