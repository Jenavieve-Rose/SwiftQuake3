// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_move.c (`AAS_DropToFloor`, `AAS_AgainstLadder`, `AAS_OnGround`, `AAS_Swimming`,
// `AAS_SetMovedir`, `AAS_JumpReachRunStart`, `AAS_WeaponJumpZVelocity`, `AAS_RocketJumpZVelocity`,
// `AAS_BFGJumpZVelocity`, `AAS_HorizontalVelocityForJump`), botlib/be_aas_bspq3.c (`AAS_Trace`,
// `AAS_PointContents`)

public import Quake3Foundation

extension AASWorld {
    /// The solid contents of the world (`CONTENTS_SOLID`, `surfaceflags.h`).
    static let solidContents: Int32 = 1

    /// The liquid contents of the world: lava, slime and water (`CONTENTS_LAVA`, `CONTENTS_SLIME`,
    /// `CONTENTS_WATER`, `surfaceflags.h`).
    static let liquidContents: Int32 = 8 | 16 | 32

    /// The straight-up direction the movement code compares floors with (`up`).
    static let up = Vector3(0, 0, 1)

    /// Moves a box down onto the floor below it, at most 100 units (`AAS_DropToFloor`).
    ///
    /// The box is traced down through the world (`AAS_Trace`, the engine's trace with entity 0 ignored) against solid
    /// only.
    ///
    /// ```swift
    /// var origin = item.origin
    /// if !world.dropToFloor(&origin, mins: item.mins, maxs: item.maxs, engine: engine) { print("in solid") }
    /// ```
    ///
    /// - Parameters:
    ///   - origin: The box's origin, which becomes where the trace stopped.
    ///   - mins: The box's lower corner, relative to its origin.
    ///   - maxs: The box's upper corner, relative to its origin.
    ///   - engine: The engine that traces through the world.
    /// - Returns: `false`, with `origin` unchanged, when the box starts in solid; otherwise, `true`.
    public func dropToFloor(
        _ origin: inout Vector3, mins: Vector3, maxs: Vector3, engine: some BotLibraryImport
    ) -> Bool {
        var end = origin
        end.z -= 100
        let trace = engine.trace(
            from: origin, mins: mins, maxs: maxs, to: end, passEntity: 0, contentMask: Self.solidContents)
        if trace.startSolid { return false }
        origin = trace.endPosition
        return true
    }

    /// Returns `true` if a standing player at a point is against a ladder; otherwise, `false` (`AAS_AgainstLadder`).
    ///
    /// When the point is in solid, the four points a unit or two to the side are tried in id's order. The area must
    /// be a ladder area a standing player fits in, and the point within 3 units of one of its ladder faces and inside
    /// it. id compares the distance with the integer `abs`, so it is cut to a whole number first.
    ///
    /// - Parameters:
    ///   - origin: The player's origin.
    ///   - engine: Where errors are printed.
    /// - Returns: Whether the player is against a ladder.
    public func isAgainstLadder(_ origin: Vector3, engine: some BotLibraryImport) -> Bool {
        var point = origin
        var area = areaNumber(at: point, engine: engine)
        for (axis, step) in [(0, Float(1)), (1, 1), (0, -2), (1, -2)] where area == 0 {
            point[axis] += step
            area = areaNumber(at: point, engine: engine)
        }
        guard area != 0 else { return false }
        let settings = file.areaSettings[Int(area)]
        guard settings.flags.contains(.ladder), settings.presence.contains(.normal) else { return false }
        let entry = file.areas[Int(area)]
        for offset in 0..<Int(entry.faceCount) {
            let number = file.faceIndex[Int(entry.firstFace) + offset]
            let face = file.faces[Int(number.magnitude)]
            guard face.flags.contains(.ladder) else { continue }
            let plane = file.planes[Int(face.plane ^ (number < 0 ? 1 : 0))]
            if Self.truncatedMagnitude(plane.normal.dot(origin) - plane.distance) < 3,
                isPoint(origin, insideFace: Int32(number.magnitude), epsilon: 0.1)
            {
                return true
            }
        }
        return false
    }

    /// Returns `true` if a player stands on ground it can stand on; otherwise, `false` (`AAS_OnGround`).
    ///
    /// The player's box is traced 10 units down through the areas. It is on the ground when the trace doesn't start
    /// in solid, hits something within those 10 units, and the plane it hits is no steeper than
    /// ``AASSettings/maximumSteepness``.
    ///
    /// - Parameters:
    ///   - origin: The player's origin.
    ///   - presence: The way the player is present, which chooses its box.
    ///   - passEntity: The entity the trace ignores; below 0, entities are ignored altogether.
    ///   - engine: Where errors are printed, and what traces against entities.
    /// - Returns: Whether the player is on the ground.
    public func isOnGround(
        _ origin: Vector3, presence: AASPresence, passEntity: Int32, engine: some BotLibraryImport
    ) -> Bool {
        var end = origin
        end.z -= 10
        let trace = traceClientBox(from: origin, to: end, presence: presence, passEntity: passEntity, engine: engine)
        if trace.startsInSolid || trace.fraction >= 1 || origin.z - trace.endPosition.z > 10 { return false }
        guard let plane = plane(trace.plane) else { return false }
        return !(plane.normal.dot(Self.up) < settings.maximumSteepness)
    }

    /// Returns `true` if there is lava, slime or water 2 units below a point; otherwise, `false` (`AAS_Swimming`).
    ///
    /// - Parameters:
    ///   - origin: The player's origin.
    ///   - engine: The engine that gives the world's contents.
    /// - Returns: Whether the player swims.
    public func isSwimming(_ origin: Vector3, engine: some BotLibraryImport) -> Bool {
        var point = origin
        point.z -= 2
        return engine.pointContents(at: point) & Self.liquidContents != 0
    }

    /// Returns the direction a mover with these angles moves in (`AAS_SetMovedir`).
    ///
    /// The map's angles `(0, -1, 0)` mean up and `(0, -2, 0)` down, as the game reads them; any others give their
    /// forward vector.
    ///
    /// ```swift
    /// AASWorld.moveDirection(for: Vector3(0, -1, 0))  // (0, 0, 1)
    /// ```
    ///
    /// - Parameter angles: The pitch, yaw and roll in degrees.
    /// - Returns: The direction, a unit vector.
    public static func moveDirection(for angles: Vector3) -> Vector3 {
        if angles == Vector3(0, -1, 0) { return Vector3(0, 0, 1) }
        if angles == Vector3(0, -2, 0) { return Vector3(0, 0, -1) }
        return Angles(pitch: angles.x, yaw: angles.y, roll: angles.z).vectors.forward
    }

    /// Returns where a bot starts running for a jump along a reachability (`AAS_JumpReachRunStart`).
    ///
    /// A player a unit above the reachability's start is pushed back, away from its end, at 400 units a second for
    /// a frame of a tenth of a second and predicted for two frames. Where it gets to is the run's start, unless it
    /// would go into slime or lava or fall far enough to be hurt: then the start itself is.
    ///
    /// - Parameters:
    ///   - reachability: The jump.
    ///   - engine: Where errors are printed, and what gives the world's contents.
    /// - Returns: The point to run from.
    public func jumpRunStart(for reachability: AASReachability, engine: some BotLibraryImport) -> Vector3 {
        var direction = Vector3(reachability.start.x - reachability.end.x, reachability.start.y - reachability.end.y, 0)
        direction.normalize()
        var start = reachability.start
        start.z += 1
        let move =
            predictClientMovement(
                entity: -1, origin: start, presence: .normal, isOnGround: true, velocity: .zero,
                commandMove: direction * 400, commandFrames: 1, maximumFrames: 2, frameTime: 0.1,
                stopEvents: [.enterWater, .enterSlime, .enterLava, .hitGroundDamage, .gap], stopArea: 0,
                visualize: false, engine: engine) ?? AASClientMove()
        if !move.stopEvent.isDisjoint(with: [.enterSlime, .enterLava, .hitGroundDamage]) { return start }
        return move.endPosition
    }

    /// Returns the upward speed a weapon's blast under a bot's feet gives it, with a jump's added
    /// (`AAS_WeaponJumpZVelocity`).
    ///
    /// The bot looks straight down and fires from 8 units above its origin, offset as the rocket launcher's muzzle is.
    /// The blast is where a line 500 units long hits solid; it hurts the bot by `radiusDamage` less half its distance
    /// from the bot's centre, the bot takes half of that, and the knockback of a 200-unit mass is
    /// 1600 × damage ÷ mass along the line from the blast to the origin. id's code does this arithmetic in double
    /// precision where its constants are doubles, and so does the port.
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - radiusDamage: The weapon's splash damage.
    ///   - engine: The engine that traces through the world.
    /// - Returns: The upward speed in units a second.
    public func weaponJumpZVelocity(
        _ origin: Vector3, radiusDamage: Float, engine: some BotLibraryImport
    ) -> Float {
        let (forward, right, _) = Angles(pitch: 90, yaw: 0, roll: 0).vectors
        var start = origin
        start.z += 8
        start.x += forward.x * 8 + right.x * 8
        start.y += forward.y * 8 + right.y * 8
        start.z += forward.z * 8 + right.z * 8 + -8
        let end = start + forward * 500
        let trace = engine.trace(
            from: start, mins: .zero, maxs: .zero, to: end, passEntity: 1, contentMask: Self.solidContents)
        let size = Vector3(-16, -16, -24) + Vector3(16, 16, 32)
        let centre = Vector3(
            Self.doubleSum(origin.x, size.x, 0.5), Self.doubleSum(origin.y, size.y, 0.5),
            Self.doubleSum(origin.z, size.z, 0.5))
        var points = Float(Double(radiusDamage) - 0.5 * Double((trace.endPosition - centre).length))
        if points < 0 { points = 0 }
        points = Float(Double(points) * 0.5)
        var direction = origin - trace.endPosition
        direction.normalize()
        let scale = 1600.0 * Double(points) / Double(Float(200))
        return Float(Double(direction.z) * scale) + settings.jumpVelocity
    }

    /// Returns the upward speed a rocket under a bot's feet gives it, with a jump's (`AAS_RocketJumpZVelocity`).
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - engine: The engine that traces through the world.
    /// - Returns: The upward speed in units a second, for the rocket's 120 points of splash damage.
    public func rocketJumpZVelocity(_ origin: Vector3, engine: some BotLibraryImport) -> Float {
        weaponJumpZVelocity(origin, radiusDamage: 120, engine: engine)
    }

    /// Returns the upward speed a BFG shot under a bot's feet gives it, with a jump's (`AAS_BFGJumpZVelocity`).
    ///
    /// id's comment says the BFG's splash damage is 1000, but its code passes the rocket's 120, so this gives what
    /// ``rocketJumpZVelocity(_:engine:)`` gives.
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - engine: The engine that traces through the world.
    /// - Returns: The upward speed in units a second.
    public func bfgJumpZVelocity(_ origin: Vector3, engine: some BotLibraryImport) -> Float {
        weaponJumpZVelocity(origin, radiusDamage: 120, engine: engine)
    }

    /// Returns the speed across that a jump with an upward speed needs to land on a point
    /// (`AAS_HorizontalVelocityForJump`).
    ///
    /// The jump's top is `zVelocity`² ÷ 2g above the start; the time to fall from there to the end and the time to
    /// rise give the flight time, and the distance across over that time is the speed. id's code does parts of this
    /// in double precision, and so does the port.
    ///
    /// ```swift
    /// let (isPossible, speed) = world.horizontalVelocityForJump(270, from: reach.start, to: reach.end)
    /// ```
    ///
    /// - Parameters:
    ///   - zVelocity: The jump's upward speed, in units a second.
    ///   - start: Where the jump starts.
    ///   - end: Where it should land.
    /// - Returns: Whether the jump can make it, and the speed across: ``AASSettings/maximumVelocity`` when it can't,
    ///   because the end is too high or too far.
    public func horizontalVelocityForJump(
        _ zVelocity: Float, from start: Vector3, to end: Vector3
    ) -> (isPossible: Bool, velocity: Float) {
        let gravity = settings.gravity
        let maximum = settings.maximumVelocity
        let rise = zVelocity / gravity
        let maximumJump = Float(0.5 * Double(gravity) * Double(rise) * Double(rise))
        let top = start.z + maximumJump
        let fall = top - end.z
        if fall < 0 { return (false, maximum) }
        let time = Float((Double(fall) / (0.5 * Double(gravity))).squareRoot())
        let direction = end - start
        if time + zVelocity / gravity == 0 { return (false, maximum) }
        let across = Double(direction.x * direction.x + direction.y * direction.y).squareRoot()
        let velocity = Float(across / Double(time + zVelocity / gravity))
        if velocity > maximum { return (false, maximum) }
        return (true, velocity)
    }

    /// Returns `base` plus `value` times a double constant, rounded to a float as C's `VectorMA` with a double
    /// literal rounds it.
    ///
    /// ```swift
    /// AASWorld.doubleSum(10, 8, 0.5)  // 14
    /// ```
    ///
    /// - Parameters:
    ///   - base: The float added to.
    ///   - value: The float scaled.
    ///   - scale: The double constant.
    /// - Returns: The sum, computed in double precision and rounded once.
    static func doubleSum(_ base: Float, _ value: Float, _ scale: Double) -> Float {
        Float(Double(base) + Double(value) * scale)
    }
}
