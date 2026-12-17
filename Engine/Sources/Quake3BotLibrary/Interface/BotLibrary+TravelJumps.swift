// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`GrappleState`, `BotResetGrapple`, `BotTravel_Grapple`,
// `BotTravel_RocketJump`, `BotTravel_BFGJump`, `BotFinishTravel_WeaponJump`, `BotTravel_JumpPad`,
// `BotFinishTravel_JumpPad`, `BotReachabilityTime`, `BotMoveInGoalArea`)

import Quake3Foundation

extension BotLibrary {
    /// A Boolean value that indicates whether the grapple is an off-hand command rather than a weapon (the
    /// `offhandgrapple` variable).
    var isOffhandGrapple: Bool { variables.value(of: "offhandgrapple") != 0 }

    /// Returns the grapple's state: 2 when it pulls, 1 when a grapple missile is out, 0 otherwise
    /// (`GrappleState`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - world: The world, for entities.
    /// - Returns: The state.
    func grappleState(_ state: BotMoveState, world: some BotLibraryImport) -> Int32 {
        if state.flags.contains(.grapplePull) { return 2 }
        let missile = AASWorld.truncatedInt32(variables.value(of: "entitytypemissile"))
        let grapple = AASWorld.truncatedInt32(variables.value(of: "weapindex_grapple"))
        var entity = navigation.nextEntity(after: 0)
        while entity != 0 {
            if navigation.entityType(entity, engine: world) == missile,
                navigation.entityInfo(entity, engine: world).weapon == grapple
            {
                return 1
            }
            entity = navigation.nextEntity(after: entity)
        }
        return 0
    }

    /// Lets go of the grapple when the bot's reachability isn't a grapple's (`BotResetGrapple`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - world: The world, for commands.
    mutating func resetGrapple(_ state: inout BotMoveState, world: some BotLibraryImport) {
        guard navigation.reachability(state.lastReachability).travel != .grappleHook else { return }
        guard state.flags.contains(.activeGrapple) || state.grappleVisibleTime != 0 else { return }
        if isOffhandGrapple { actions.command(client: state.client, variables.text(of: "cmd_grappleoff"), in: world) }
        state.flags.remove(.activeGrapple)
        state.grappleVisibleTime = 0
    }

    /// Lets go of the grapple and makes the bot choose a new reachability.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - world: The world, for commands.
    private mutating func releaseGrapple(_ state: inout BotMoveState, world: some BotLibraryImport) {
        if isOffhandGrapple { actions.command(client: state.client, variables.text(of: "cmd_grappleoff"), in: world) }
        state.flags.remove(.activeGrapple)
        state.flags.insert(.grappleReset)
        state.reachabilityTime = 0
    }

    /// Aims and fires the grapple at a reachability's end, then lets it pull (`BotTravel_Grapple`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces, entities and commands.
    /// - Returns: The move result.
    mutating func travelGrapple(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        if state.flags.contains(.grappleReset) {
            if isOffhandGrapple {
                actions.command(client: state.client, variables.text(of: "cmd_grappleoff"), in: world)
            }
            state.flags.remove(.activeGrapple)
            return result
        }
        if AASWorld.truncatedInt32(variables.value(of: "offhandgrapple")) == 0 {
            result.weapon = AASWorld.truncatedInt32(variables.value(of: "weapindex_grapple"))
            result.flags.insert(.movementWeapon)
        }
        if state.flags.contains(.activeGrapple) {
            let hold = grappleState(state, world: world)
            let toEnd = reachability.end - state.origin
            let distance = Self.length(Vector3(toEnd.x, toEnd.y, 0))
            if hold != 0 && distance < 48 {
                if state.lastGrappleDistance - distance < 1 {
                    releaseGrapple(&state, world: world)
                    return result
                }
            } else if hold == 0 || (hold == 2 && distance > state.lastGrappleDistance - 2) {
                if Double(state.grappleVisibleTime) < Double(navigation.time) - 0.4 {
                    releaseGrapple(&state, world: world)
                    return result
                }
            } else {
                state.grappleVisibleTime = navigation.time
            }
            if AASWorld.truncatedInt32(variables.value(of: "offhandgrapple")) == 0 {
                actions.attack(client: state.client)
            }
            state.lastGrappleDistance = distance
            return result
        }
        state.grappleVisibleTime = navigation.time
        var direction = reachability.start - state.origin
        if !state.flags.contains(.swimming) { direction.z = 0 }
        let eye = state.origin + state.viewOffset
        let distance = direction.normalize()
        result.idealViewAngles = Self.viewAngles(reachability.end - eye)
        result.flags.insert(.movementView)
        if distance < 5,
            abs(Self.angleDifference(result.idealViewAngles.x, state.viewAngles.x)) < 2,
            abs(Self.angleDifference(result.idealViewAngles.y, state.viewAngles.y)) < 2
        {
            let trace = world.trace(
                from: eye, mins: .zero, maxs: .zero, to: reachability.end, passEntity: state.entity, contentMask: 1)
            if Self.length(reachability.end - trace.endPosition) > 16 {
                result.isFailure = true
                return result
            }
            if isOffhandGrapple {
                actions.command(client: state.client, variables.text(of: "cmd_grappleon"), in: world)
            } else {
                actions.attack(client: state.client)
            }
            state.flags.insert(.activeGrapple)
            state.lastGrappleDistance = 999_999
        } else {
            let speed: Float = distance < 70 ? 300 - (300 - 4 * distance) : 400
            checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
            actions.move(client: state.client, direction: direction, speed: speed)
            result.movementDirection = direction
        }
        let area = navigation.areaNumber(at: state.origin, engine: world)
        if area != 0 && area != state.reachabilityArea { state.reachabilityTime = 0 }
        return result
    }

    /// Walks to a weapon jump's start, then looks down, jumps and fires (`BotTravel_RocketJump`,
    /// `BotTravel_BFGJump`).
    ///
    /// The rocket jump checks the view against the angles it wants; id's BFG jump checks it against a result it
    /// hadn't filled yet, which is zero here.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - weaponVariable: `weapindex_rocketlauncher` or `weapindex_bfg10k`.
    /// - Returns: The move result.
    mutating func travelWeaponJump(
        _ state: inout BotMoveState, _ reachability: AASReachability, weaponVariable: String
    ) -> BotMoveResult {
        var result = BotMoveResult()
        var (direction, distance) = Self.horizontal(reachability.start - state.origin)
        if weaponVariable == "weapindex_rocketlauncher" {
            result.idealViewAngles = Self.viewAngles(direction)
            result.idealViewAngles.x = 90
        }
        if distance < 5,
            abs(Self.angleDifference(result.idealViewAngles.x, state.viewAngles.x)) < 5,
            abs(Self.angleDifference(result.idealViewAngles.y, state.viewAngles.y)) < 5
        {
            direction = Self.horizontal(reachability.end - state.origin).direction
            actions.jump(client: state.client)
            actions.attack(client: state.client)
            actions.move(client: state.client, direction: direction, speed: 800)
            state.jumpReachability = state.lastReachability
        } else {
            if distance > 80 { distance = 80 }
            actions.move(client: state.client, direction: direction, speed: 400 - (400 - 5 * distance))
        }
        result.idealViewAngles = Self.viewAngles(direction)
        result.idealViewAngles.x = 90
        actions.view(client: state.client, angles: result.idealViewAngles)
        result.flags.insert(.movementViewSet)
        let weapon = AASWorld.truncatedInt32(variables.value(of: weaponVariable))
        actions.selectWeapon(client: state.client, weapon)
        result.weapon = weapon
        result.flags.insert(.movementWeapon)
        result.movementDirection = direction
        return result
    }

    /// Steers a weapon-jumping bot onto the reachability's end (`BotFinishTravel_WeaponJump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    /// - Returns: The move result.
    mutating func finishWeaponJump(_ state: inout BotMoveState, _ reachability: AASReachability) -> BotMoveResult {
        var result = BotMoveResult()
        guard state.jumpReachability != 0 else { return result }
        let control =
            airControl(state.origin, velocity: state.velocity, goal: reachability.end)
            ?? (Self.horizontal(reachability.end - state.origin).direction, 400)
        actions.move(client: state.client, direction: control.direction, speed: control.speed)
        result.movementDirection = control.direction
        return result
    }

    /// Walks onto a jump pad (`BotTravel_JumpPad`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelJumpPad(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        let direction = Self.horizontal(reachability.start - state.origin).direction
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: direction, speed: 400)
        result.movementDirection = direction
        return result
    }

    /// Steers a bot a jump pad threw onto the reachability's end (`BotFinishTravel_JumpPad`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func finishJumpPad(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        let control =
            airControl(state.origin, velocity: state.velocity, goal: reachability.end)
            ?? (Self.horizontal(reachability.end - state.origin).direction, 400)
        checkBlocked(state, direction: control.direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: control.direction, speed: control.speed)
        result.movementDirection = control.direction
        return result
    }

    /// Returns the seconds a bot keeps a reachability before choosing again (`BotReachabilityTime`).
    ///
    /// - Parameters:
    ///   - reachability: The reachability.
    ///   - world: The world, for the message about an unknown travel.
    /// - Returns: 5 to 10 by travel, 8 for an unknown one.
    static func reachabilityTime(_ reachability: AASReachability, world: some BotLibraryImport) -> Float {
        switch reachability.travel {
        case .walk, .crouch, .barrierJump, .walkOffLedge, .jump, .swim, .waterJump, .teleport: return 5
        case .ladder, .rocketJump, .bfgJump: return 6
        case .elevator, .jumpPad, .functionBob: return 10
        case .grappleHook: return 8
        default:
            world.print(.error, "travel type \(reachability.travelType) not implemented yet\n")
            return 8
        }
    }

    /// Walks or swims to a goal in the bot's own area (`BotMoveInGoalArea`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - goal: The goal.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func moveInGoalArea(_ state: inout BotMoveState, goal: BotGoal, world: some BotLibraryImport)
        -> BotMoveResult
    {
        var result = BotMoveResult()
        let swimming = state.flags.contains(.swimming)
        var direction = Vector3(
            goal.origin.x - state.origin.x, goal.origin.y - state.origin.y,
            swimming ? goal.origin.z - state.origin.z : 0)
        result.travelType = swimming ? AASTravel.swim.rawValue : AASTravel.walk.rawValue
        var distance = direction.normalize()
        if distance > 100 { distance = 100 }
        var speed = 400 - (400 - 4 * distance)
        if speed < 10 { speed = 0 }
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: direction, speed: speed)
        result.movementDirection = direction
        if swimming {
            result.idealViewAngles = Self.viewAngles(direction)
            result.flags.insert(.swimView)
        }
        state.lastReachability = 0
        state.lastArea = 0
        state.lastGoalArea = goal.area
        state.lastOrigin = state.origin
        return result
    }
}
