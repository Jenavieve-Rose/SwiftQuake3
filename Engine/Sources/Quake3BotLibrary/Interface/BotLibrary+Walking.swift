// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotGapDistance`, `BotCheckBarrierJump`, `BotWalkInDirection`,
// `BotCheckBlocked`, `PREDICTIONTIME_JUMP`)

import Quake3Foundation

extension BotLibrary {
    /// The height a bot steps up without jumping (the `sv_step` variable, `sv_maxstep`).
    var maximumStep: Float { variables.value(of: "sv_step") }

    /// The height of the highest barrier a bot jumps (`sv_maxbarrier`).
    var maximumBarrier: Float { variables.value(of: "sv_maxbarrier") }

    /// Returns `origin` plus `direction` scaled by a double, as id's `VectorMA` computes with a double scale:
    /// each sum in double, rounded once.
    ///
    /// - Parameters:
    ///   - origin: The start.
    ///   - scale: The scale, in double as C promoted it.
    ///   - direction: The direction.
    /// - Returns: The point.
    static func multiplyAdd(_ origin: Vector3, _ scale: Double, _ direction: Vector3) -> Vector3 {
        Vector3(
            Float(Double(origin.x) + Double(direction.x) * scale),
            Float(Double(origin.y) + Double(direction.y) * scale),
            Float(Double(origin.z) + Double(direction.z) * scale))
    }

    /// Returns a vector without its height, normalized, and its length before (the `hordir` lines of id's travel
    /// code).
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The horizontal direction and the horizontal length.
    static func horizontal(_ vector: Vector3) -> (direction: Vector3, length: Float) {
        var direction = Vector3(vector.x, vector.y, 0)
        let length = direction.normalize()
        return (direction, length)
    }

    /// Returns the distance to a gap ahead of a bot, 1 when it is already off the ground, or 0 for none
    /// (`BotGapDistance`).
    ///
    /// The ground is probed every 8 units up to 100 units along `direction`; a drop of more than a step and 8
    /// units, onto anything but water, is a gap.
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - direction: The horizontal direction, normalized.
    ///   - entity: The bot's entity, which the traces ignore.
    ///   - world: The world, for traces.
    /// - Returns: The distance.
    func gapDistance(_ origin: Vector3, direction: Vector3, entity: Int32, world: some BotLibraryImport) -> Float {
        let below = navigation.traceClientBox(
            from: origin, to: origin - Vector3(0, 0, 60), presence: .crouch, passEntity: entity, engine: world)
        guard below.fraction < 1 else { return 1 }
        var height = below.endPosition.z + 1
        var distance: Float = 8
        while distance <= 100 {
            defer { distance += 8 }
            var start = origin + direction * distance
            start.z = height + 24
            var end = start
            end.z -= 48 + maximumBarrier
            let trace = navigation.traceClientBox(
                from: start, to: end, presence: .crouch, passEntity: entity, engine: world)
            guard !trace.startsInSolid else { continue }
            if trace.endPosition.z < height - maximumStep - 8 {
                var bottom = trace.endPosition
                bottom.z -= 20
                if world.pointContents(at: bottom) & 32 != 0 { break }
                return distance
            }
            height = trace.endPosition.z
        }
        return 0
    }

    /// Jumps a barrier ahead of a bot if one is there and low enough (`BotCheckBarrierJump`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state, which gains ``BotMovementFlags/barrierJump``.
    ///   - direction: The direction the bot moves.
    ///   - speed: The speed.
    ///   - world: The world, for traces.
    /// - Returns: `true` if the bot jumps; otherwise, `false`.
    mutating func checkBarrierJump(
        _ state: inout BotMoveState, direction: Vector3, speed: Float, world: some BotLibraryImport
    ) -> Bool {
        var up = state.origin
        up.z += maximumBarrier
        var trace = navigation.traceClientBox(
            from: state.origin, to: up, presence: .normal, passEntity: state.entity, engine: world)
        guard !trace.startsInSolid, trace.endPosition.z - state.origin.z >= maximumStep else { return false }
        let forward = Self.horizontal(direction).direction
        var end = Self.multiplyAdd(state.origin, Double(state.thinkTime * speed) * 0.5, forward)
        end.z = trace.endPosition.z
        trace = navigation.traceClientBox(
            from: trace.endPosition, to: end, presence: .normal, passEntity: state.entity, engine: world)
        guard !trace.startsInSolid else { return false }
        end = trace.endPosition
        end.z = state.origin.z
        trace = navigation.traceClientBox(
            from: trace.endPosition, to: end, presence: .normal, passEntity: state.entity, engine: world)
        guard !trace.startsInSolid, trace.fraction < 1, trace.endPosition.z - state.origin.z >= maximumStep else {
            return false
        }
        actions.jump(client: state.client)
        actions.move(client: state.client, direction: forward, speed: speed)
        state.flags.insert(.barrierJump)
        return true
    }

    /// Walks a bot in a direction if the move ends well, jumping gaps and barriers on the way
    /// (`BotWalkInDirection`).
    ///
    /// On the ground the move is predicted for two frames, or a jump for up to 29 tenths of a second; it fails
    /// into slime, lava or a damaging fall, at a gap, or when it gets less than half a think's worth of speed. In
    /// the air the bot only steers while rising slowly after a barrier jump.
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - direction: The direction.
    ///   - speed: The speed.
    ///   - type: How to move.
    ///   - world: The world, for traces and prediction.
    /// - Returns: `true` if the bot moves; otherwise, `false`.
    mutating func walkInDirection(
        _ state: inout BotMoveState, direction: Vector3, speed: Float, type: BotMovementType,
        world: some BotLibraryImport
    ) -> Bool {
        if navigation.isOnGround(
            state.origin, presence: AASPresence(rawValue: state.presence), passEntity: state.entity, engine: world)
        {
            state.flags.insert(.onGround)
        }
        guard state.flags.contains(.onGround) else {
            if state.flags.contains(.barrierJump), state.velocity.z < 50 {
                actions.move(client: state.client, direction: direction, speed: speed)
            }
            return true
        }
        if checkBarrierJump(&state, direction: direction, speed: speed, world: world) { return true }
        state.flags.remove(.barrierJump)
        var type = type
        let presence: AASPresence = type.contains(.crouch) && !type.contains(.jump) ? .crouch : .normal
        let forward = Self.horizontal(direction).direction
        if !type.contains(.jump), gapDistance(state.origin, direction: forward, entity: state.entity, world: world) > 0
        {
            type.insert(.jump)
        }
        var command = forward * speed
        let isJumping = type.contains(.jump)
        // PREDICTIONTIME_JUMP / 0.1 is 29.999... in double, which id's int truncates to 29.
        let maximumFrames: Int32 = isJumping ? 29 : 2
        if isJumping { command.z = 400 }
        var start = state.origin
        start.z += 0.5
        let move =
            navigation.predictClientMovement(
                entity: state.entity, origin: start, presence: presence, isOnGround: true, velocity: state.velocity,
                commandMove: command, commandFrames: isJumping ? 1 : 2, maximumFrames: maximumFrames, frameTime: 0.1,
                stopEvents: isJumping
                    ? [.hitGround, .hitGroundDamage, .enterWater, .enterSlime, .enterLava]
                    : [.hitGroundDamage, .enterWater, .enterSlime, .enterLava],
                stopArea: 0, visualize: false, engine: world) ?? AASClientMove()
        if move.frames >= maximumFrames && isJumping { return false }
        if !move.stopEvent.isDisjoint(with: [.enterSlime, .enterLava, .hitGroundDamage]) { return false }
        if move.stopEvent.contains(.hitGround) {
            var heading = move.velocity
            _ = heading.normalize()
            if gapDistance(move.endPosition, direction: heading, entity: state.entity, world: world) > 0 {
                return false
            }
            if gapDistance(move.endPosition, direction: forward, entity: state.entity, world: world) > 0 {
                return false
            }
        }
        let moved = Vector3(move.endPosition.x - state.origin.x, move.endPosition.y - state.origin.y, 0)
        if Double(Self.length(moved)) < Double(speed * state.thinkTime) * 0.5 { return false }
        if isJumping { actions.jump(client: state.client) }
        if type.contains(.crouch) { actions.crouch(client: state.client) }
        actions.move(client: state.client, direction: forward, speed: speed)
        return true
    }

    /// Marks a move result blocked when an entity is in the bot's way, or under it in an area without
    /// reachabilities (`BotCheckBlocked`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - direction: The direction the bot moves.
    ///   - checksBottom: Whether to look under the bot too.
    ///   - result: The move result to mark.
    ///   - world: The world, for traces.
    func checkBlocked(
        _ state: BotMoveState, direction: Vector3, checksBottom: Bool, result: inout BotMoveResult,
        world: some BotLibraryImport
    ) {
        let presence = AASPresence(rawValue: state.presence)
        var box = navigation.presenceBoundingBox(presence, engine: world)
        let dot = direction.x * 0 + direction.y * 0 + direction.z * 1
        if Double(abs(dot)) < 0.7 {
            box.mins.z += maximumStep
            box.maxs.z -= 10
        }
        let ahead = world.trace(
            from: state.origin, mins: box.mins, maxs: box.maxs, to: state.origin + direction * 3,
            passEntity: state.entity, contentMask: Self.playerSolid | 0x200_0000)
        if !ahead.startSolid, ahead.entity != Self.worldEntity, ahead.entity != Self.noEntity {
            result.isBlocked = true
            result.blockingEntity = ahead.entity
        } else if checksBottom, navigation.reachabilityCount(ofArea: state.area, engine: world) == 0 {
            box = navigation.presenceBoundingBox(presence, engine: world)
            let below = world.trace(
                from: state.origin, mins: box.mins, maxs: box.maxs, to: state.origin + Vector3(0, 0, -3),
                passEntity: state.entity, contentMask: Self.playerSolid)
            if !below.startSolid, below.entity != Self.worldEntity, below.entity != Self.noEntity {
                result.isBlocked = true
                result.blockingEntity = below.entity
                result.flags.insert(.onTopOfObstacle)
            }
        }
    }
}
