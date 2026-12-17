// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotMoveToGoal`, `BotClearMoveResult`, `AVOIDREACH_TIME`)

import Quake3Foundation

extension BotLibrary {
    /// Moves a bot one frame towards a goal (`BotMoveToGoal`).
    ///
    /// A bot on the ground, swimming or against a ladder finds its area and either walks to a goal in it or keeps
    /// (or chooses again) the reachability that leads there, and travels it. A bot in the air finishes the
    /// travel of its last reachability, or of a jump pad it passed. A bot standing on a plat or bobbing platform
    /// takes the mover's reachability; on any other entity but a door or static model it is blocked.
    ///
    /// ```swift
    /// let result = library.moveToGoal(state, goal: goal, travelFlags: .default, world: world)
    /// if result.isBlocked { avoid(result.blockingEntity) }
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's move state.
    ///   - goal: The goal, or `nil`, which fails.
    ///   - travelFlags: The travel the route may use.
    ///   - world: The world, for traces, routes and commands.
    /// - Returns: The move result.
    public mutating func moveToGoal(
        _ handle: Int32, goal: BotGoal?, travelFlags: AASRouteFlags, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        guard var state = movement.state(handle, print: world.print) else { return result }
        defer { movement.states[Int(handle)] = state }
        resetGrapple(&state, world: world)
        guard let goal else {
            result.isFailure = true
            return result
        }
        state.flags.subtract([.swimming, .againstLadder])
        let presence = AASPresence(rawValue: state.presence)
        if navigation.isOnGround(state.origin, presence: presence, passEntity: state.entity, engine: world) {
            state.flags.insert(.onGround)
        }
        if state.flags.contains(.onGround), !standOnEntity(&state, result: &result, world: world) { return result }
        if navigation.isSwimming(state.origin, engine: world) { state.flags.insert(.swimming) }
        if navigation.isAgainstLadder(state.origin, engine: world) { state.flags.insert(.againstLadder) }
        if !state.flags.isDisjoint(with: [.onGround, .swimming, .againstLadder]) {
            moveOnGround(&state, goal: goal, travelFlags: travelFlags, result: &result, world: world)
        } else {
            moveInAir(&state, goal: goal, travelFlags: travelFlags, result: &result, world: world)
        }
        if result.isBlocked { state.reachabilityTime -= 10 * state.thinkTime }
        state.lastOrigin = state.origin
        return result
    }

    /// Takes the reachability of a mover the bot stands on, or marks the result blocked by what it stands on
    /// (the on-ground part of `BotMoveToGoal`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - result: The move result.
    ///   - world: The world, for traces and messages.
    /// - Returns: `false` when the move ends here, blocked; otherwise, `true`.
    private mutating func standOnEntity(
        _ state: inout BotMoveState, result: inout BotMoveResult, world: some BotLibraryImport
    ) -> Bool {
        let entity = entityUnderBot(state, world: world)
        guard entity != -1 else { return true }
        let model = navigation.entityModelIndex(entity, engine: world)
        guard model >= 0 && model < Int32(BotMovementSystem.modelCount) else { return true }
        let blocked = { (result: inout BotMoveResult) in
            result.isBlocked = true
            result.blockingEntity = entity
            result.flags.insert(.onTopOfObstacle)
        }
        switch movement.kind(of: model) {
        case .plat, .bobbing:
            let isPlat = movement.kind(of: model) == .plat
            let last = navigation.reachability(state.lastReachability)
            if last.travel != (isPlat ? .elevator : .functionBob) || last.face & 0xFFFF != model {
                let number = navigation.nextModelReachability(after: 0, model: model)
                guard number != 0 else {
                    if developer != 0 {
                        let name = isPlat ? "func_plat" : "func_bobbing"
                        world.print(.message, "client \(state.client): on \(name) without reachability\n")
                    }
                    blocked(&result)
                    return false
                }
                state.lastReachability = number
                state.reachabilityTime =
                    navigation.time + Self.reachabilityTime(navigation.reachability(number), world: world)
            }
            result.flags.insert(isPlat ? .onTopOfElevator : .onTopOfBobbing)
        case .staticModel, .door:
            state.area = fuzzyPointReachabilityArea(state.origin, world: world)
            if navigation.reachabilityCount(ofArea: state.area, engine: world) == 0 {
                blocked(&result)
                return false
            }
        case .other:
            blocked(&result)
            return false
        }
        return true
    }

    /// Moves a bot that stands, swims or climbs: keeps or chooses a reachability and travels it (the first
    /// branch of `BotMoveToGoal`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - goal: The goal.
    ///   - travelFlags: The travel the route may use.
    ///   - result: The move result.
    ///   - world: The world.
    private mutating func moveOnGround(
        _ state: inout BotMoveState, goal: BotGoal, travelFlags: AASRouteFlags, result: inout BotMoveResult,
        world: some BotLibraryImport
    ) {
        state.area = fuzzyPointReachabilityArea(state.origin, world: world)
        guard state.area != 0 else {
            result.isFailure = true
            result.isBlocked = true
            result.blockingEntity = 0
            result.type = .inSolidArea
            return
        }
        if state.area == goal.area {
            result = moveInGoalArea(&state, goal: goal, world: world)
            return
        }
        var number = keptReachability(state, goal: goal, travelFlags: travelFlags, result: result)
        var found = BotMoveResultFlags()
        if number == 0 {
            number = reachabilityToGoal(
                from: state.origin, area: state.area, lastGoalArea: state.lastGoalArea, lastArea: state.lastArea,
                avoiding: state, goal: goal, travelFlags: travelFlags, moveTravelFlags: travelFlags,
                spots: state.activeAvoidSpots, flags: &found, world: world)
            state.reachabilityArea = state.area
            state.jumpReachability = 0
            state.flags.remove(.grappleReset)
            if number != 0 {
                let chosen = navigation.reachability(number)
                state.reachabilityTime = navigation.time + Self.reachabilityTime(chosen, world: world)
                addToAvoidReachabilities(&state, number: number, time: 6)
            }
        }
        state.lastReachability = number
        state.lastGoalArea = goal.area
        state.lastArea = state.area
        guard number != 0 else {
            result.isFailure = true
            result.flags.formUnion(found)
            return
        }
        let reachability = navigation.reachability(number)
        result.travelType = reachability.travelType
        if let travelled = travel(&state, reachability, world: world) { result = travelled }
        result.travelType = reachability.travelType
        result.flags.formUnion(found)
    }

    /// Returns the bot's reachability if it still holds, or 0 to choose again (the checks of `BotMoveToGoal`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - goal: The goal.
    ///   - travelFlags: The travel allowed.
    ///   - result: The move result so far, whose flags say whether the bot rides a bobbing platform.
    /// - Returns: The reachability, or 0.
    private func keptReachability(
        _ state: BotMoveState, goal: BotGoal, travelFlags: AASRouteFlags, result: BotMoveResult
    ) -> Int32 {
        let number = state.lastReachability
        guard number != 0 else { return 0 }
        let reachability = navigation.reachability(number)
        let now = navigation.time
        guard navigation.travelFlag(forType: reachability.travelType).isDisjoint(with: travelFlags) == false else {
            return 0
        }
        switch reachability.travel {
        case .grappleHook:
            return state.reachabilityTime < now || state.flags.contains(.grappleReset) ? 0 : number
        case .elevator, .functionBob:
            return state.area == reachability.area || state.reachabilityTime < now ? 0 : number
        default:
            let isStale =
                state.lastGoalArea != goal.area || state.reachabilityTime < now || state.lastArea != state.area
            return isStale ? 0 : number
        }
    }

    /// Travels a reachability from the ground (the first switch of `BotMoveToGoal`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world.
    /// - Returns: The travel's result, or `nil` for an unknown travel, which leaves the result as it was.
    private mutating func travel(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult? {
        switch reachability.travel {
        case .walk: return travelWalk(&state, reachability, world: world)
        case .crouch: return travelCrouch(&state, reachability, world: world)
        case .barrierJump: return travelBarrierJump(&state, reachability, world: world)
        case .ladder: return travelLadder(&state, reachability)
        case .walkOffLedge: return travelWalkOffLedge(&state, reachability, world: world)
        case .jump: return travelJump(&state, reachability, world: world)
        case .swim: return travelSwim(&state, reachability, world: world)
        case .waterJump: return travelWaterJump(&state, reachability)
        case .teleport: return travelTeleport(&state, reachability, world: world)
        case .elevator: return travelElevator(&state, reachability, world: world)
        case .grappleHook: return travelGrapple(&state, reachability, world: world)
        case .rocketJump: return travelWeaponJump(&state, reachability, weaponVariable: "weapindex_rocketlauncher")
        case .bfgJump: return travelWeaponJump(&state, reachability, weaponVariable: "weapindex_bfg10k")
        case .jumpPad: return travelJumpPad(&state, reachability, world: world)
        case .functionBob: return travelBobbing(&state, reachability, world: world)
        default:
            world.print(.fatal, "travel type \(reachability.travelType & AASTravel.mask) not implemented yet\n")
            return nil
        }
    }

    /// Moves a bot in the air: finds the jump pad it passed, if any, and finishes its last reachability's travel
    /// (the second branch of `BotMoveToGoal`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - goal: The goal.
    ///   - travelFlags: The travel the route may use.
    ///   - result: The move result.
    ///   - world: The world.
    private mutating func moveInAir(
        _ state: inout BotMoveState, goal: BotGoal, travelFlags: AASRouteFlags, result: inout BotMoveResult,
        world: some BotLibraryImport
    ) {
        let end = Self.multiplyAdd(state.origin, Double(-2 * state.thinkTime), state.velocity)
        let areas = navigation.traceAreas(from: state.origin, to: end, maximum: 16, engine: world)
        var foundJumpPad = false
        for crossed in areas.reversed() where navigation.isJumpPadArea(crossed.area) {
            foundJumpPad = true
            var unused = BotMoveResultFlags()
            var number = reachabilityToGoal(
                from: end, area: crossed.area, lastGoalArea: state.lastGoalArea, lastArea: state.lastArea,
                avoiding: state, goal: goal, travelFlags: travelFlags, moveTravelFlags: .jumpPad,
                spots: state.activeAvoidSpots, flags: &unused, world: world)
            if number == 0 {
                number = navigation.nextReachability(ofArea: crossed.area, after: 0, engine: world)
                while number != 0, navigation.reachability(number).travel != .jumpPad {
                    number = navigation.nextReachability(ofArea: crossed.area, after: number, engine: world)
                }
            }
            if number != 0 {
                state.lastReachability = number
                state.lastArea = crossed.area
                break
            }
        }
        if developer != 0, foundJumpPad, state.lastReachability == 0 {
            world.print(.message, "client \(state.client) didn't find jumppad reachability\n")
        }
        guard state.lastReachability != 0 else { return }
        let reachability = navigation.reachability(state.lastReachability)
        result.travelType = reachability.travelType
        let finished: BotMoveResult?
        switch reachability.travel {
        case .walk: finished = travelWalk(&state, reachability, world: world)
        case .crouch, .teleport: finished = nil
        case .barrierJump: finished = finishBarrierJump(&state, reachability, world: world)
        case .ladder: finished = travelLadder(&state, reachability)
        case .walkOffLedge: finished = finishWalkOffLedge(&state, reachability, world: world)
        case .jump: finished = finishJump(&state, reachability)
        case .swim: finished = travelSwim(&state, reachability, world: world)
        case .waterJump: finished = finishWaterJump(&state, reachability, world: world)
        case .elevator: finished = finishElevator(&state, reachability, world: world)
        case .grappleHook: finished = travelGrapple(&state, reachability, world: world)
        case .rocketJump, .bfgJump: finished = finishWeaponJump(&state, reachability)
        case .jumpPad: finished = finishJumpPad(&state, reachability, world: world)
        case .functionBob: finished = finishBobbing(&state, reachability, world: world)
        default:
            world.print(
                .fatal, "(last) travel type \(reachability.travelType & AASTravel.mask) not implemented yet\n")
            finished = nil
        }
        if let finished { result = finished }
        result.travelType = reachability.travelType
    }
}
