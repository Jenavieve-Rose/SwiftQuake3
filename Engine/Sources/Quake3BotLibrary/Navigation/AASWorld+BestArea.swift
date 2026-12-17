// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_BestReachableLinkArea`, `AAS_GetJumpPadInfo`,
// `AAS_BestReachableFromJumpPadArea`, `AAS_BestReachableArea`), botlib/be_aas_entity.c
// (`AAS_BestReachableEntityArea`), botlib/be_aas_route.c (`AAS_RandomGoalArea`)

public import Quake3Foundation

extension AASWorld {
    /// Returns the area a goal at a point is best reached in, and the point to go to (`AAS_BestReachableArea`).
    ///
    /// The point's own area is used, or else the first area found nudging the point by up to 16 units sideways and
    /// 16 up. The crouching box is then dropped up to 50 units from a quarter unit above, and the area where it lands
    /// taken. A point in no area gives the first grounded or swimming area of those the box at the point touches,
    /// or the first of them.
    ///
    /// ```swift
    /// let (area, goalOrigin) = world.bestReachableArea(at: origin, mins: mins, maxs: maxs, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - origin: The goal's point.
    ///   - mins: The goal's lower corner, relative to `origin`.
    ///   - maxs: The goal's upper corner, relative to `origin`.
    ///   - engine: Where errors are printed.
    /// - Returns: The area, 0 for none, and the point to go to.
    public mutating func bestReachableArea(
        at origin: Vector3, mins: Vector3, maxs: Vector3, engine: some BotLibraryImport
    ) -> (area: Int32, goalOrigin: Vector3) {
        guard isLoaded else {
            engine.print(.error, "AAS_BestReachableArea: aas not loaded\n")
            return (0, .zero)
        }
        var start = origin
        var area = areaNumber(at: start, engine: engine)
        var rise: Float = 0
        while rise < 5, area == 0 {
            var step: Float = 0
            while step < 5, area == 0 {
                for sideways in [Float(-1), 0, 1] where area == 0 {
                    for forward in [Float(-1), 0, 1] where area == 0 {
                        start = origin
                        start.x += step * 4 * sideways
                        start.y += step * 4 * forward
                        start.z += rise * 4
                        area = areaNumber(at: start, engine: engine)
                    }
                }
                step += 1
            }
            rise += 1
        }
        if area != 0 {
            let end = Vector3(start.x, start.y, start.z - 50)
            start.z = Float(Double(start.z) + 0.25)
            let trace = traceClientBox(from: start, to: end, presence: .crouch, passEntity: -1, engine: engine)
            guard !trace.startsInSolid else { return (area, start) }
            let landed = areaNumber(at: trace.endPosition, engine: engine)
            if landed != 0 { return (landed, trace.endPosition) }
        }
        let first = linkClientBox(
            mins: origin + mins, maxs: origin + maxs, entity: -1, presence: .crouch, engine: engine)
        let best = bestReachableLinkArea(first)
        links.unlink(from: first)
        return (best, origin)
    }

    /// Returns the area an entity is best reached in: the first grounded or swimming area it is linked into, or else
    /// the first (`AAS_BestReachableEntityArea`).
    ///
    /// - Parameter entity: The entity's number.
    /// - Returns: The area, 0 for an entity linked into none.
    public func bestReachableArea(ofEntity entity: Int32) -> Int32 {
        guard entities.indices.contains(Int(entity)) else { return 0 }
        return bestReachableLinkArea(entities[Int(entity)].firstAreaLink)
    }

    /// Returns the first grounded or swimming area of a list of links, or else the first area in it
    /// (`AAS_BestReachableLinkArea`).
    ///
    /// - Parameter first: The first link of the list, or `nil` for none.
    /// - Returns: The area, 0 for none.
    private func bestReachableLinkArea(_ first: Int?) -> Int32 {
        var areas: [Int32] = []
        var link = first
        while let current = link {
            areas.append(links[current].area)
            link = links[current].nextArea
        }
        return areas.first { isGroundedArea($0) || isSwimArea($0) } ?? areas.first { $0 != 0 } ?? 0
    }

    /// Returns the jump pad area that a box at a point lands from, when a player thrown by a jump pad would touch the
    /// box within 30 tenths of a second (`AAS_BestReachableFromJumpPadArea`).
    ///
    /// Each `trigger_push` of the map is tried in turn: its push is worked out (``jumpPadPush(_:engine:)``), its box
    /// linked as a crouching player's, and a player thrown from it predicted. The first pad whose player touches the
    /// box gives its jump pad area with the largest volume.
    ///
    /// - Parameters:
    ///   - origin: The box's point.
    ///   - mins: The box's lower corner, relative to `origin`.
    ///   - maxs: The box's upper corner, relative to `origin`.
    ///   - visualize: The library's `bot_visualizejumppads` variable.
    ///   - engine: Where messages are printed, and what the prediction traces against.
    /// - Returns: The area, 0 for none.
    public mutating func bestReachableFromJumpPadArea(
        at origin: Vector3, mins: Vector3, maxs: Vector3, visualize: Bool, engine: some BotLibraryImport
    ) -> Int32 {
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            guard
                bspEntities.value(forKey: "classname", in: entity, capacity: BSPEntities.valueCapacity, engine: engine)
                    == "trigger_push", let pad = jumpPadPush(entity, engine: engine)
            else { continue }
            let first = linkClientBox(mins: pad.mins, maxs: pad.maxs, entity: -1, presence: .crouch, engine: engine)
            var areas: [Int32] = []
            var link = first
            while let current = link {
                areas.append(links[current].area)
                link = links[current].nextArea
            }
            guard areas.contains(where: { isJumpPadArea($0) }) else {
                engine.print(.message, "trigger_push not in any jump pad area\n")
                links.unlink(from: first)
                continue
            }
            let move = clientMovementHitBox(
                entity: -1, origin: pad.start, presence: .normal, isOnGround: false, velocity: pad.velocity,
                commandMove: .zero, commandFrames: 0, maximumFrames: 30, frameTime: 0.1, mins: origin + mins,
                maxs: origin + maxs, visualize: visualize, engine: engine)
            if (move?.frames ?? 0) < 30 {
                var best: Int32 = 0
                var bestVolume: Float = 0
                for area in areas where isJumpPadArea(area) {
                    let volume = volume(ofArea: area)
                    if volume >= bestVolume {
                        best = area
                        bestVolume = volume
                    }
                }
                links.unlink(from: first)
                return best
            }
            links.unlink(from: first)
        }
        return 0
    }

    /// Returns where a `trigger_push` throws a player from, its box and the speed it throws at
    /// (`AAS_GetJumpPadInfo`).
    ///
    /// The start is where a crouching player dropped from 64 units above the brush's centre lands, an eighth of a unit
    /// up. The speed reaches the target's height at the top of the throw: up at the time to fall that height times
    /// gravity, across at the distance over that time, times 1.1.
    ///
    /// - Parameters:
    ///   - entity: The trigger's entity number.
    ///   - engine: Where messages are printed, and what gives the brush's bounds.
    /// - Returns: The start, the brush's box in the world and the speed; `nil` without a target or a time.
    func jumpPadPush(
        _ entity: Int32, engine: some BotLibraryImport
    ) -> (start: Vector3, mins: Vector3, maxs: Vector3, velocity: Vector3)? {
        let model = bspEntities.value(forKey: "model", in: entity, capacity: BSPEntities.valueCapacity, engine: engine)
        let modelNumber = model.map { String(gameBytes: Array($0.gameBytes.dropFirst())).integerPrefix } ?? 0
        let bounds = engine.modelBounds(model: modelNumber, angles: .zero)
        let mins = bounds.origin + bounds.mins
        let maxs = bounds.origin + bounds.maxs
        let centre = (mins + maxs) * 0.5
        let trace = traceClientBox(
            from: centre + Vector3(0, 0, 64), to: centre, presence: .crouch, passEntity: -1, engine: engine)
        var start = centre
        if trace.startsInSolid {
            engine.print(.message, "trigger_push start solid\n")
        } else {
            start = trace.endPosition
        }
        start.z = Float(Double(start.z) + 0.125)
        let target = bspEntities.value(
            forKey: "target", in: entity, capacity: BSPEntities.valueCapacity, engine: engine)
        var other = bspEntities.next(after: 0)
        while other != 0 {
            let name = bspEntities.value(
                forKey: "targetname", in: other, capacity: BSPEntities.valueCapacity, engine: engine)
            if let name, name == (target ?? "") { break }
            other = bspEntities.next(after: other)
        }
        guard other != 0 else {
            engine.print(.message, "trigger_push without target entity \(target ?? "")\n")
            return nil
        }
        let destination = bspEntities.vector(forKey: "origin", in: other, engine: engine) ?? .zero
        let gravity = settings.gravity
        let time = Float((Double(destination.z - centre.z) / (0.5 * Double(gravity))).squareRoot())
        guard time != 0 else {
            engine.print(.message, "trigger_push without time\n")
            return nil
        }
        var velocity = destination - centre
        let distance = velocity.normalize()
        let speed = distance / time * 1.1
        velocity *= speed
        velocity.z = time * gravity
        return (start, mins, maxs, velocity)
    }

    /// Picks a goal area at random that a route from an area reaches: a swimming area, or one whose centre is above
    /// ground in the area with more than 300 square units of ground (`AAS_RandomGoalArea`).
    ///
    /// The search starts at a random area and goes through every area once, wrapping round to area 1.
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - flags: The travel flags the route may use.
    ///   - random: The library's generator, for `random()`.
    ///   - engine: Where errors are printed.
    /// - Returns: The goal area and the point to go to, or `nil` when none is found.
    public mutating func randomGoalArea(
        from area: Int32, flags: AASRouteFlags, random: inout WindowsRandom, engine: some BotLibraryImport
    ) -> (area: Int32, origin: Vector3)? {
        guard reachabilityCount(ofArea: area, engine: engine) != 0 else { return nil }
        let count = Int32(file.areas.count)
        var candidate = Self.truncatedInt32(Float(count) * random.nextFraction())
        for _ in 0..<count {
            if candidate <= 0 || candidate >= count { candidate = 1 }
            defer { candidate += 1 }
            guard reachabilityCount(ofArea: candidate, engine: engine) != 0 else { continue }
            let centre = file.areas[Int(area)].center
            guard travelTime(fromArea: area, origin: centre, toArea: candidate, flags: flags, engine: engine) > 0 else {
                continue
            }
            let goalCentre = file.areas[Int(candidate)].center
            if isSwimArea(candidate) { return (candidate, goalCentre) }
            let trace = traceClientBox(
                from: goalCentre, to: goalCentre - Vector3(0, 0, 300), presence: .crouch, passEntity: -1, engine: engine
            )
            if !trace.startsInSolid, trace.fraction < 1, areaNumber(at: trace.endPosition, engine: engine) == candidate,
                groundSurfaceArea(ofArea: candidate) > 300
            {
                return (candidate, trace.endPosition)
            }
        }
        return nil
    }
}
