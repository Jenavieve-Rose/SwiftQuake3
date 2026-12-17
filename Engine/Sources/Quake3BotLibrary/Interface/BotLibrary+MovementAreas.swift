// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotFuzzyPointReachabilityArea`, `BotReachabilityArea`, `BotValidTravel`,
// `DistanceFromLineSquared`, `VectorDistanceSquared`, `BotAvoidSpots`, `BotGetReachabilityToGoal`)

public import Quake3Foundation

extension BotLibrary {
    /// The entity number a trace gives when it hits nothing (`ENTITYNUM_NONE`).
    static let noEntity: Int32 = 1023

    /// The entity number of the world (`ENTITYNUM_WORLD`).
    static let worldEntity: Int32 = 1022

    /// The contents that stop a walking player (`CONTENTS_SOLID | CONTENTS_PLAYERCLIP`).
    static let playerSolid: Int32 = 1 | 0x10000

    /// Returns the area with reachabilities nearest a point (`BotFuzzyPointReachabilityArea`).
    ///
    /// The point's own area wins if it has reachabilities, then an area a 4-unit trace up crosses; otherwise the
    /// nearest such area crossed by traces 8 units sideways and 12 up or down, one height at a time. Failing all
    /// that, the first area found.
    ///
    /// - Parameters:
    ///   - origin: The point.
    ///   - world: The world, for areas.
    /// - Returns: The area, 0 for none.
    func fuzzyPointReachabilityArea(_ origin: Vector3, world: some BotLibraryImport) -> Int32 {
        var first: Int32 = 0
        let area = navigation.areaNumber(at: origin, engine: world)
        if area != 0 {
            first = area
            if navigation.reachabilityCount(ofArea: area, engine: world) != 0 { return area }
        }
        let up = navigation.traceAreas(from: origin, to: origin + Vector3(0, 0, 4), maximum: 10, engine: world)
        if let found = up.first(where: { navigation.reachabilityCount(ofArea: $0.area, engine: world) != 0 }) {
            return found.area
        }
        var best: (distance: Float, area: Int32) = (999_999, 0)
        for z in [Float(1), 0, -1] {
            for x in [Float(1), 0, -1] {
                for y in [Float(1), 0, -1] {
                    let end = origin + Vector3(x * 8, y * 8, z * 12)
                    for crossed in navigation.traceAreas(from: origin, to: end, maximum: 10, engine: world) {
                        if navigation.reachabilityCount(ofArea: crossed.area, engine: world) != 0 {
                            let distance = Self.length(crossed.point - origin)
                            if distance < best.distance { best = (distance, crossed.area) }
                        }
                        if first == 0 { first = crossed.area }
                    }
                }
            }
            if best.area != 0 { return best.area }
        }
        return first
    }

    /// Returns the area with reachabilities a bot stands in, minding the mover or ground under it
    /// (`BotReachabilityArea`).
    ///
    /// On a plat or bobbing platform it is the area of the mover's first reachability; elsewhere the fuzzy area
    /// of the origin, or of the ground up to 800 units below.
    ///
    /// ```swift
    /// let area = library.reachabilityArea(at: origin, client: 1, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - client: The bot's client, which the trace ignores.
    ///   - world: The world, for traces and areas.
    /// - Returns: The area, 0 for none.
    public func reachabilityArea(at origin: Vector3, client: Int32, world: some BotLibraryImport) -> Int32 {
        let box = navigation.presenceBoundingBox(.crouch, engine: world)
        let trace = world.trace(
            from: origin, mins: box.mins, maxs: box.maxs, to: origin + Vector3(0, 0, -3), passEntity: client,
            contentMask: Self.playerSolid)
        guard !trace.startSolid, trace.fraction < 1, trace.entity != Self.noEntity else {
            return fuzzyPointReachabilityArea(origin, world: world)
        }
        guard trace.entity != Self.worldEntity else { return fuzzyPointReachabilityArea(origin, world: world) }
        let model = navigation.entityModelIndex(trace.entity, engine: world)
        let kind = movement.kind(of: model)
        if kind == .plat || kind == .bobbing {
            let number = navigation.nextModelReachability(after: 0, model: model)
            if number != 0 { return navigation.reachability(number).area }
        }
        if navigation.isSwimming(origin, engine: world) { return fuzzyPointReachabilityArea(origin, world: world) }
        let area = fuzzyPointReachabilityArea(origin, world: world)
        if area != 0 && navigation.reachabilityCount(ofArea: area, engine: world) != 0 { return area }
        var point = origin
        let down = navigation.traceClientBox(
            from: point, to: point - Vector3(0, 0, 800), presence: .crouch, passEntity: -1, engine: world)
        if !down.startsInSolid { point = down.endPosition }
        return fuzzyPointReachabilityArea(point, world: world)
    }

    /// Returns `true` if a reachability's travel and its area's contents are allowed; otherwise, `false`
    /// (`BotValidTravel`).
    ///
    /// - Parameters:
    ///   - reachability: The reachability.
    ///   - flags: The allowed travel flags.
    /// - Returns: Whether the bot may use it.
    func isValidTravel(_ reachability: AASReachability, flags: AASRouteFlags) -> Bool {
        navigation.travelFlag(forType: reachability.travelType).subtracting(flags).isEmpty
            && navigation.contentsTravelFlags(ofArea: reachability.area).subtracting(flags).isEmpty
    }

    /// Returns the squared distance from a point to a segment (`DistanceFromLineSquared`).
    ///
    /// The point is projected on the line through the segment (`AAS_ProjectPointOntoVector`); when the
    /// projection falls outside the segment on any axis, the distance is to the nearer end on that axis.
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - first: The segment's first end.
    ///   - second: The segment's second end.
    /// - Returns: The squared distance.
    static func distanceFromLineSquared(_ point: Vector3, _ first: Vector3, _ second: Vector3) -> Float {
        var direction = second - first
        _ = direction.normalize()
        let along = point - first
        let dot = along.x * direction.x + along.y * direction.y + along.z * direction.z
        let projection = first + direction * dot
        for axis in 0..<3
        where (projection[axis] > first[axis] && projection[axis] > second[axis])
            || (projection[axis] < first[axis] && projection[axis] < second[axis])
        {
            let nearer =
                abs(projection[axis] - first[axis]) < abs(projection[axis] - second[axis]) ? first : second
            return squaredLength(point - nearer)
        }
        return squaredLength(point - projection)
    }

    /// Returns a vector's squared length, summed in id's order (`VectorLengthSquared`).
    ///
    /// - Parameter vector: The vector.
    /// - Returns: `x² + y² + z²`.
    static func squaredLength(_ vector: Vector3) -> Float {
        vector.x * vector.x + vector.y * vector.y + vector.z * vector.z
    }

    /// Returns how a reachability passes the avoid spots: 0 when clear, otherwise the kind of the spot that
    /// blocks it (`BotAvoidSpots`).
    ///
    /// A spot blocks when the way to the reachability's start passes within its radius closer than the spot is to
    /// the bot, or, for travel the bot walks, when the reachability itself does. id's test for other travel
    /// forgets to store a new distance and repeats the first test; that is kept.
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - reachability: The reachability.
    ///   - spots: The spots.
    /// - Returns: 0, or the blocking spot's kind; 1 (always) stops the search.
    static func avoidSpotKind(_ origin: Vector3, _ reachability: AASReachability, spots: ArraySlice<BotAvoidSpot>)
        -> Int32
    {
        let notBetween: Set<AASTravel> = [
            .walkOffLedge, .jump, .teleport, .elevator, .grappleHook, .rocketJump, .bfgJump, .jumpPad, .functionBob,
        ]
        let checksBetween = reachability.travel.map { !notBetween.contains($0) } ?? true
        var kind: Int32 = 0
        for spot in spots {
            let radius = spot.radius * spot.radius
            let distance = distanceFromLineSquared(spot.origin, origin, reachability.start)
            if distance < radius && squaredLength(origin - spot.origin) > distance {
                kind = spot.kind
            } else if checksBetween {
                let between = distanceFromLineSquared(spot.origin, reachability.start, reachability.end)
                if between < radius && squaredLength(reachability.start - spot.origin) > between { kind = spot.kind }
            } else if distance < radius && squaredLength(reachability.start - spot.origin) > distance {
                kind = spot.kind
            }
            if kind == 1 { return kind }
        }
        return kind
    }

    /// Returns the reachability out of an area that reaches a goal soonest (`BotGetReachabilityToGoal`).
    ///
    /// Reachabilities tried too often, leading back where the bot came from, not allowed, with no route on, or
    /// blocked by an avoid spot are skipped; the time is the route from the reachability's end plus its own.
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - area: The bot's area.
    ///   - lastGoalArea: The goal area of the last move.
    ///   - lastArea: The area of the last move.
    ///   - state: The avoided reachabilities, from the bot's move state.
    ///   - goal: The goal.
    ///   - travelFlags: The travel the route may use.
    ///   - moveTravelFlags: The travel the first reachability may use.
    ///   - spots: The avoid spots.
    ///   - flags: Gains ``BotMoveResultFlags/blockedByAvoidSpot`` when a spot blocked one.
    ///   - world: The world, for routes.
    /// - Returns: The reachability's number, 0 for none.
    mutating func reachabilityToGoal(
        from origin: Vector3, area: Int32, lastGoalArea: Int32, lastArea: Int32, avoiding state: BotMoveState,
        goal: BotGoal, travelFlags: AASRouteFlags, moveTravelFlags: AASRouteFlags, spots: ArraySlice<BotAvoidSpot>,
        flags: inout BotMoveResultFlags, world: some BotLibraryImport
    ) -> Int32 {
        guard area != 0 else { return 0 }
        var (routeFlags, moveFlags) = (travelFlags, moveTravelFlags)
        if navigation.isDoNotEnterArea(area) || navigation.isDoNotEnterArea(goal.area) {
            routeFlags.insert(.doNotEnter)
            moveFlags.insert(.doNotEnter)
        }
        var best: (time: Int32, number: Int32) = (0, 0)
        var number = navigation.nextReachability(ofArea: area, after: 0, engine: world)
        while number != 0 {
            defer { number = navigation.nextReachability(ofArea: area, after: number, engine: world) }
            let now = navigation.time
            if let slot = state.avoidReachabilities.indices.first(where: {
                state.avoidReachabilities[$0] == number && state.avoidReachabilityTimes[$0] >= now
            }), state.avoidReachabilityTries[slot] > 4 {
                continue
            }
            let reachability = navigation.reachability(number)
            if lastGoalArea == goal.area && reachability.area == lastArea { continue }
            guard isValidTravel(reachability, flags: moveFlags) else { continue }
            var time = navigation.travelTime(
                fromArea: reachability.area, origin: reachability.end, toArea: goal.area, flags: routeFlags,
                engine: world)
            guard time != 0 else { continue }
            if Self.avoidSpotKind(origin, reachability, spots: spots) != 0 {
                flags.insert(.blockedByAvoidSpot)
                continue
            }
            time += Int32(reachability.travelTime)
            if best.time == 0 || time < best.time { best = (time, number) }
        }
        return best.number
    }
}
