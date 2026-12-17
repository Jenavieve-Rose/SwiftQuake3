// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotTravel_Walk`, `BotTravel_Crouch`, `BotTravel_BarrierJump`,
// `BotFinishTravel_BarrierJump`, `BotTravel_Swim`, `BotTravel_WaterJump`, `BotFinishTravel_WaterJump`,
// `AngleDiff`)

import Quake3Foundation

extension BotLibrary {
    /// Returns the view angles that look along a direction (`Vector2Angles`, `vectoangles`).
    ///
    /// - Parameter direction: The direction.
    /// - Returns: Pitch, yaw and roll in degrees.
    static func viewAngles(_ direction: Vector3) -> Vector3 {
        let angles = Angles(direction: direction)
        return Vector3(angles.pitch, angles.yaw, angles.roll)
    }

    /// Returns the difference of two angles folded into -180…180 the way id's `AngleDiff` does.
    ///
    /// - Parameters:
    ///   - first: The first angle in degrees.
    ///   - second: The second angle in degrees.
    /// - Returns: `first - second`, less 360 above 180 or plus 360 below -180.
    static func angleDifference(_ first: Float, _ second: Float) -> Float {
        let difference = first - second
        if first > second { return difference > 180 ? difference - 360 : difference }
        return difference < -180 ? difference + 360 : difference
    }

    /// Returns a random number from -1 to 1 from the library's generator (`crandom`), in double as id's macro
    /// gives it.
    ///
    /// - Returns: The number.
    mutating func signedRandom() -> Double { 2.0 * (Double(random.nextFraction()) - 0.5) }

    /// Walks to a reachability's start and on to its end (`BotTravel_Walk`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelWalk(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        var (direction, distance) = Self.horizontal(reachability.start - state.origin)
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        if distance < 10 { (direction, distance) = Self.horizontal(reachability.end - state.origin) }
        if !navigation.presence(ofArea: reachability.area, engine: world).contains(.normal), distance < 20 {
            actions.crouch(client: state.client)
        }
        let gap = gapDistance(state.origin, direction: direction, entity: state.entity, world: world)
        let speed: Float
        if state.flags.contains(.walk) {
            speed = gap > 0 ? 200 - (180 - 1 * gap) : 200
            actions.walk(client: state.client)
        } else {
            speed = gap > 0 ? 400 - (360 - 2 * gap) : 400
        }
        actions.move(client: state.client, direction: direction, speed: speed)
        result.movementDirection = direction
        return result
    }

    /// Crouches towards a reachability's end (`BotTravel_Crouch`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelCrouch(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        let direction = Self.horizontal(reachability.end - state.origin).direction
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.crouch(client: state.client)
        actions.move(client: state.client, direction: direction, speed: 400)
        result.movementDirection = direction
        return result
    }

    /// Walks to a barrier and jumps it within 9 units (`BotTravel_BarrierJump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelBarrierJump(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        var (direction, distance) = Self.horizontal(reachability.start - state.origin)
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        if distance < 9 {
            actions.jump(client: state.client)
        } else {
            if distance > 60 { distance = 60 }
            actions.move(client: state.client, direction: direction, speed: 360 - (360 - 6 * distance))
        }
        result.movementDirection = direction
        return result
    }

    /// Moves onto the barrier once the jump stops rising fast (`BotFinishTravel_BarrierJump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func finishBarrierJump(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        guard state.velocity.z < 250 else { return result }
        let direction = Self.horizontal(reachability.end - state.origin).direction
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: direction, speed: 400)
        result.movementDirection = direction
        return result
    }

    /// Swims to a reachability's start, looking where it swims (`BotTravel_Swim`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for traces.
    /// - Returns: The move result.
    mutating func travelSwim(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        var direction = reachability.start - state.origin
        _ = direction.normalize()
        checkBlocked(state, direction: direction, checksBottom: true, result: &result, world: world)
        actions.move(client: state.client, direction: direction, speed: 400)
        result.movementDirection = direction
        result.idealViewAngles = Self.viewAngles(direction)
        result.flags.insert(.swimView)
        return result
    }

    /// Swims forward and up out of the water towards a reachability's end (`BotTravel_WaterJump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    /// - Returns: The move result.
    mutating func travelWaterJump(_ state: inout BotMoveState, _ reachability: AASReachability) -> BotMoveResult {
        var result = BotMoveResult()
        var direction = reachability.end - state.origin
        let distance = Self.horizontal(direction).length
        direction.z = Float(Double(direction.z) + (15 + signedRandom() * 40))
        _ = direction.normalize()
        actions.moveForward(client: state.client)
        if distance < 40 { actions.moveUp(client: state.client) }
        result.idealViewAngles = Self.viewAngles(direction)
        result.flags.insert(.movementView)
        result.movementDirection = direction
        return result
    }

    /// Climbs out of the water onto a reachability's end (`BotFinishTravel_WaterJump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - reachability: The reachability.
    ///   - world: The world, for contents.
    /// - Returns: The move result.
    mutating func finishWaterJump(
        _ state: inout BotMoveState, _ reachability: AASReachability, world: some BotLibraryImport
    ) -> BotMoveResult {
        var result = BotMoveResult()
        guard !state.flags.contains(.waterJump) else { return result }
        // id looks 32 units down, for q2dm4 near the red armour and the megahealth.
        guard world.pointContents(at: state.origin - Vector3(0, 0, 32)) & (8 | 16 | 32) != 0 else { return result }
        var direction = reachability.end - state.origin
        direction.x = Float(Double(direction.x) + signedRandom() * 10)
        direction.y = Float(Double(direction.y) + signedRandom() * 10)
        direction.z = Float(Double(direction.z) + (70 + signedRandom() * 10))
        _ = direction.normalize()
        actions.move(client: state.client, direction: direction, speed: 400)
        result.idealViewAngles = Self.viewAngles(direction)
        result.flags.insert(.movementView)
        result.movementDirection = direction
        return result
    }
}
