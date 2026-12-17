// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_route.c (`AAS_PredictRoute`, `AAS_NearestHideArea`, `AAS_AreaVisible`),
// botlib/be_aas_main.c (`AAS_ProjectPointOntoVector`)

public import Quake3Foundation

extension AASWorld {
    /// Follows the route from an area towards a goal area, reachability by reachability, until it reaches the goal or
    /// meets one of the events asked for (`AAS_PredictRoute`).
    ///
    /// Each step asks for the next reachability from where the last ended. The time of each step is the step's
    /// travel time plus the time across the *first* area from `origin` to the step's start, as id's code counted it.
    /// It stops after `maximumAreas` steps or once the time passes `maximumTime` (0 for no limit), and after as many
    /// steps as there are areas.
    ///
    /// ```swift
    /// let (reached, route) = world.predictRoute(fromArea: area, origin: origin, toArea: goal, flags: .default,
    ///     maximumAreas: 0, maximumTime: 0, stopEvents: [.enterContents], stopContents: .lava, stopFlags: [],
    ///     stopArea: 0, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: Where the route starts.
    ///   - goal: The goal area.
    ///   - flags: The travel flags the route may use.
    ///   - maximumAreas: The most steps, 0 for no limit.
    ///   - maximumTime: The most time in hundredths of a second, 0 for no limit.
    ///   - stopEvents: The events to stop on.
    ///   - stopContents: The contents whose entry stops the prediction, with ``AASRouteStopEvents/enterContents``.
    ///   - stopFlags: The travel flags whose use stops it, with ``AASRouteStopEvents/useTravelType``.
    ///   - stopArea: The area whose entry stops it, with ``AASRouteStopEvents/enterArea``.
    ///   - engine: Where areas out of range are printed.
    /// - Returns: Whether it stopped on an event or at the goal, and where it ended.
    public mutating func predictRoute(
        fromArea area: Int32, origin: Vector3, toArea goal: Int32, flags: AASRouteFlags, maximumAreas: Int32,
        maximumTime: Int32, stopEvents: AASRouteStopEvents, stopContents: AASAreaContents, stopFlags: AASRouteFlags,
        stopArea: Int32, engine: some BotLibraryImport
    ) -> (Bool, AASPredictedRoute) {
        var route = AASPredictedRoute(
            endPosition: origin, endArea: goal, stopEvent: [], endContents: [], endTravelFlags: [], time: 0)
        var current = area
        var position = origin
        var steps: Int32 = 0
        while current != goal, maximumAreas == 0 || steps < maximumAreas, Int(steps) < file.areas.count {
            steps += 1
            let number = reachabilityToGoal(
                fromArea: current, origin: position, toArea: goal, flags: flags, engine: engine)
            guard number != 0 else {
                route.stopEvent = .noRoute
                return (false, route)
            }
            let reachability = file.reachabilities[Int(number)]
            let stepTime =
                Int32(areaTravelTime(area, from: origin, to: reachability.start)) + Int32(reachability.travelTime)
            if stopEvents.contains(.useTravelType) {
                if !travelFlag(forType: reachability.travelType).isDisjoint(with: stopFlags) {
                    route.stopEvent = .useTravelType
                    route.endArea = current
                    route.endContents = file.areaSettings[Int(current)].contents
                    route.endTravelFlags = travelFlag(forType: reachability.travelType)
                    route.endPosition = reachability.start
                    return (true, route)
                }
                if !contentsTravelFlags(ofArea: reachability.area).isDisjoint(with: stopFlags) {
                    route.stopEvent = .useTravelType
                    route.endArea = reachability.area
                    route.endContents = file.areaSettings[Int(reachability.area)].contents
                    route.endTravelFlags = contentsTravelFlags(ofArea: reachability.area)
                    route.endPosition = reachability.end
                    route.time += stepTime
                    return (true, route)
                }
            }
            let run = routing.reachabilityAreas[Int(number)]
            for passed in routing.reachabilityAreaIndex[run.first..<run.first + run.count] + [reachability.area] {
                let contents = file.areaSettings[Int(passed)].contents
                if stopEvents.contains(.enterContents), !contents.isDisjoint(with: stopContents) {
                    route.stopEvent = .enterContents
                    route.endArea = passed
                    route.endContents = contents
                    route.endPosition = reachability.end
                    route.time += stepTime
                    return (true, route)
                }
                if stopEvents.contains(.enterArea), passed == stopArea {
                    route.stopEvent = .enterArea
                    route.endArea = passed
                    route.endContents = contents
                    route.endPosition = reachability.start
                    return (true, route)
                }
            }
            route.time += stepTime
            route.endArea = reachability.area
            route.endContents = file.areaSettings[Int(reachability.area)].contents
            route.endTravelFlags = travelFlag(forType: reachability.travelType)
            route.endPosition = reachability.end
            current = reachability.area
            position = reachability.end
            if maximumTime != 0, route.time > maximumTime { break }
        }
        return (current == goal, route)
    }

    /// Returns the nearest area a bot can hide in from an enemy (`AAS_NearestHideArea`).
    ///
    /// A flood out from the bot's area along the reachabilities, never into the enemy's area nor past within 40
    /// units of the enemy, with a cost for going nearer the enemy of ten times the distance gained. Since id's
    /// `AAS_AreaVisible` always says no, the first area the flood reaches better than any so far is taken, and the
    /// flood only goes on for cheaper ones: the result is the cheapest area reached.
    ///
    /// ```swift
    /// let hide = world.nearestHideArea(from: origin, area: area, enemyOrigin: enemy, enemyArea: enemyArea,
    ///     flags: .default)
    /// ```
    ///
    /// - Parameters:
    ///   - origin: Where the bot is.
    ///   - area: The bot's area.
    ///   - enemyOrigin: Where the enemy is.
    ///   - enemyArea: The enemy's area.
    ///   - flags: The travel flags the bot may use.
    /// - Returns: The area, or 0 for none.
    public mutating func nearestHideArea(
        from origin: Vector3, area: Int32, enemyOrigin: Vector3, enemyArea: Int32, flags: AASRouteFlags
    ) -> Int32 {
        guard routing.hideUpdates.indices.contains(Int(area)) else { return 0 }
        for index in routing.hideTravelTimes.indices { routing.hideTravelTimes[index] = 0 }
        var bestTime: UInt16 = 0
        var bestArea: Int32 = 0
        routing.hideUpdates[Int(area)].area = area
        routing.hideUpdates[Int(area)].start = origin
        routing.hideUpdates[Int(area)].travelTime = 0
        routing.hideUpdates[Int(area)].next = nil
        var queue = UpdateQueue(head: Int(area), tail: Int(area))
        while let current = queue.head {
            queue.head = routing.hideUpdates[current].next
            if queue.head == nil { queue.tail = nil }
            routing.hideUpdates[current].isInList = false
            let settings = file.areaSettings[Int(routing.hideUpdates[current].area)]
            for offset in 0..<Int(max(0, settings.reachableAreaCount)) {
                let reachability = file.reachabilities[Int(settings.firstReachableArea) + offset]
                if !travelFlag(forType: reachability.travelType).isSubset(of: flags) { continue }
                if !contentsTravelFlags(ofArea: reachability.area).isSubset(of: flags) { continue }
                let next = reachability.area
                if next == enemyArea { continue }
                let update = routing.hideUpdates[current]
                guard let time = hideStepTime(update, reachability, enemyOrigin: enemyOrigin) else { continue }
                if bestTime != 0, time >= bestTime { continue }
                guard routing.hideTravelTimes[Int(next)] == 0 || routing.hideTravelTimes[Int(next)] > time else {
                    continue
                }
                bestTime = time
                bestArea = next
                routing.hideTravelTimes[Int(next)] = time
                routing.hideUpdates[Int(next)].area = next
                routing.hideUpdates[Int(next)].travelTime = time
                routing.hideUpdates[Int(next)].start = reachability.end
                if !routing.hideUpdates[Int(next)].isInList { queue.append(Int(next), to: &routing.hideUpdates) }
            }
        }
        return bestArea
    }

    /// Returns the cost of one step of the hiding flood, or `nil` when the step passes within 40 units of the enemy.
    ///
    /// The cost is the time so far, the time across the area from where it was entered to the reachability's start,
    /// and the reachability's time, in 16 bits; then, when the step's end is nearer the enemy than its start, ten
    /// times the distance gained, added in single precision and cut back to 16 bits.
    ///
    /// - Parameters:
    ///   - update: The flood's record of the area the step leaves.
    ///   - reachability: The step.
    ///   - enemyOrigin: Where the enemy is.
    /// - Returns: The cost, or `nil`.
    private func hideStepTime(
        _ update: AASRoutingUpdate, _ reachability: AASReachability, enemyOrigin: Vector3
    ) -> UInt16? {
        var time = UInt16(
            truncatingIfNeeded: Int32(update.travelTime)
                + Int32(areaTravelTime(update.area, from: update.start, to: reachability.start))
                + Int32(reachability.travelTime))
        let projected = Self.project(enemyOrigin, ontoLineFrom: update.start, to: reachability.end)
        var outside = false
        for axis in 0..<3 {
            let value = projected[axis]
            if (value > update.start[axis] && value > reachability.end[axis])
                || (value < update.start[axis] && value < reachability.end[axis])
            {
                outside = true
                break
            }
        }
        let nearest = outside ? enemyOrigin - reachability.end : enemyOrigin - projected
        let distanceAfter = nearest.length
        if distanceAfter < 40 { return nil }
        let distanceBefore = (enemyOrigin - update.start).length
        if distanceAfter < distanceBefore {
            let sum = Float(time) + (distanceBefore - distanceAfter) * 10
            time = UInt16(truncatingIfNeeded: Int64(Self.truncatedInt32(sum)))
        }
        return time
    }

    /// Returns the point nearest `point` on the line through `start` and `end` (`AAS_ProjectPointOntoVector`).
    ///
    /// ```swift
    /// AASWorld.project(Vector3(5, 5, 0), ontoLineFrom: .zero, to: Vector3(10, 0, 0))  // (5, 0, 0)
    /// ```
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - start: A point on the line.
    ///   - end: Another point on the line.
    /// - Returns: The projection, in single precision as id's code made it.
    static func project(_ point: Vector3, ontoLineFrom start: Vector3, to end: Vector3) -> Vector3 {
        let offset = point - start
        var direction = end - start
        direction.normalize()
        let along = offset.dot(direction)
        return start + direction * along
    }
}
