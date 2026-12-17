// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_route.c (`AAS_AreaRouteToGoalArea`, `AAS_AreaTravelTimeToGoalArea`,
// `AAS_AreaReachabilityToGoalArea`, `AAS_ReachabilityFromNum`, `AAS_NextAreaReachability`,
// `AAS_NextModelReachability`)

public import Quake3Foundation

extension AASWorld {
    /// Returns the shortest route from an area to a goal area: its travel time and the reachability that starts it
    /// (`AAS_AreaRouteToGoalArea`).
    ///
    /// Inside one cluster the time comes from the goal's area cache. Otherwise it is the best, over the portals of
    /// the start's cluster, of the time to the portal, the portal's time to the goal from the goal's portal cache,
    /// and the longest time through the portal's area. With an `origin`, the time across the start area from the
    /// origin to the reachability's start is added. Either area being do-not-enter allows do-not-enter areas. Times
    /// are kept in 16 bits where id's were. The caches used least recently are freed first to keep them within
    /// their bound (``boundRoutingCaches()``).
    ///
    /// ```swift
    /// if let route = world.route(fromArea: area, origin: origin, toArea: goal, flags: .default, engine: engine) {
    ///     let next = world.file.reachabilities[Int(route.reachability)]
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: Where in the start area the route starts, or `nil` to count from the area's reachabilities.
    ///   - goal: The goal area.
    ///   - flags: The travel flags the route may use.
    ///   - engine: Where areas out of range are printed, with the library's developer messages on.
    /// - Returns: The time in hundredths of a second and the reachability's number, 0 when the start is the goal;
    ///   `nil` when routing isn't made, an area is out of range, or there is no route.
    public mutating func route(
        fromArea area: Int32, origin: Vector3?, toArea goal: Int32, flags: AASRouteFlags, engine: some BotLibraryImport
    ) -> (travelTime: Int32, reachability: Int32)? {
        guard isInitialized else { return nil }
        if area == goal { return (1, 0) }
        guard area > 0, Int(area) < file.areas.count else {
            if isDeveloper { engine.print(.error, "AAS_AreaTravelTimeToGoalArea: areanum \(area) out of range\n") }
            return nil
        }
        guard goal > 0, Int(goal) < file.areas.count else {
            if isDeveloper { engine.print(.error, "AAS_AreaTravelTimeToGoalArea: goalareanum \(goal) out of range\n") }
            return nil
        }
        boundRoutingCaches()
        var flags = flags
        if isDoNotEnterArea(area) || isDoNotEnterArea(goal) { flags.insert(.doNotEnter) }
        if let shared = sharedCluster(area, goal) {
            // id's code gives up when the start is no reachability area of the shared cluster, but tries the
            // portals when the goal's cache has no time for it.
            let cache = areaRoutingCache(cluster: shared, area: goal, flags: flags)
            let slot = Int(clusterAreaNumber(inCluster: shared, area: area))
            guard slot < file.clusters[Int(shared)].reachabilityAreaCount else { return nil }
            if cachedTravelTime(cache, slot) != 0 {
                return finishInsideCluster(area: area, origin: origin, cache: cache, slot: slot)
            }
        }
        return routeThroughPortals(fromArea: area, origin: origin, toArea: goal, flags: flags)
    }

    /// Returns the travel time of the shortest route from an area to a goal area (`AAS_AreaTravelTimeToGoalArea`).
    ///
    /// ```swift
    /// let time = world.travelTime(fromArea: area, origin: origin, toArea: goal, flags: .default, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: Where in the start area the route starts, or `nil` to count from the area's reachabilities.
    ///   - goal: The goal area.
    ///   - flags: The travel flags the route may use.
    ///   - engine: Where areas out of range are printed, with the library's developer messages on.
    /// - Returns: The time in hundredths of a second, 1 when the start is the goal, 0 when there is no route.
    public mutating func travelTime(
        fromArea area: Int32, origin: Vector3?, toArea goal: Int32, flags: AASRouteFlags, engine: some BotLibraryImport
    ) -> Int32 {
        route(fromArea: area, origin: origin, toArea: goal, flags: flags, engine: engine)?.travelTime ?? 0
    }

    /// Returns the reachability that starts the shortest route from an area to a goal area
    /// (`AAS_AreaReachabilityToGoalArea`).
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: Where in the start area the route starts, or `nil` to count from the area's reachabilities.
    ///   - goal: The goal area.
    ///   - flags: The travel flags the route may use.
    ///   - engine: Where areas out of range are printed, with the library's developer messages on.
    /// - Returns: The reachability's number, 0 when the start is the goal or there is no route.
    public mutating func reachabilityToGoal(
        fromArea area: Int32, origin: Vector3?, toArea goal: Int32, flags: AASRouteFlags, engine: some BotLibraryImport
    ) -> Int32 {
        route(fromArea: area, origin: origin, toArea: goal, flags: flags, engine: engine)?.reachability ?? 0
    }

    /// Returns the cluster two areas share, counting a portal as in both its clusters.
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - goal: The goal area.
    /// - Returns: The shared cluster, or `nil` when the areas are in no cluster together.
    private func sharedCluster(_ area: Int32, _ goal: Int32) -> Int32? {
        var cluster = file.areaSettings[Int(area)].cluster
        var goalCluster = file.areaSettings[Int(goal)].cluster
        if cluster < 0, goalCluster > 0 {
            let portal = file.portals[Int(-cluster)]
            if portal.frontCluster == goalCluster || portal.backCluster == goalCluster { cluster = goalCluster }
        } else if cluster > 0, goalCluster < 0 {
            let portal = file.portals[Int(-goalCluster)]
            if portal.frontCluster == cluster || portal.backCluster == cluster { goalCluster = cluster }
        }
        guard cluster > 0, goalCluster > 0, cluster == goalCluster else { return nil }
        return cluster
    }

    /// Returns the route read from the goal's area cache in the shared cluster.
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: Where the route starts, or `nil`.
    ///   - cache: The goal's area cache.
    ///   - slot: The start's number in the cluster.
    /// - Returns: The time, with the crossing of the start area from `origin`, and the reachability.
    private func finishInsideCluster(area: Int32, origin: Vector3?, cache: Int, slot: Int) -> (Int32, Int32) {
        let reachability = file.areaSettings[Int(area)].firstReachableArea + cachedReachability(cache, slot)
        let time = Int32(cachedTravelTime(cache, slot))
        guard let origin else { return (time, reachability) }
        let start = file.reachabilities[Int(reachability)].start
        return (time + Int32(areaTravelTime(area, from: origin, to: start)), reachability)
    }

    /// Returns the shortest route that leaves the start's cluster through one of its portals, the second half of
    /// `AAS_AreaRouteToGoalArea`.
    ///
    /// Without an `origin`, id's code never set the reachability inside the loop and returned whatever its caller's
    /// variable held; the port reads it as 0, as id's code does when that variable starts at 0 (see
    /// `Reference/DIFFERENCES.md`).
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: Where the route starts, or `nil`.
    ///   - goal: The goal area.
    ///   - flags: The travel flags the route may use, do-not-enter added where it applies.
    /// - Returns: The time and reachability, or `nil` when no portal leads to the goal.
    private mutating func routeThroughPortals(
        fromArea area: Int32, origin: Vector3?, toArea goal: Int32, flags: AASRouteFlags
    ) -> (travelTime: Int32, reachability: Int32)? {
        let cluster = file.areaSettings[Int(area)].cluster
        var goalCluster = file.areaSettings[Int(goal)].cluster
        if goalCluster < 0 { goalCluster = file.portals[Int(-goalCluster)].frontCluster }
        let portalCache = portalRoutingCache(cluster: goalCluster, area: goal, flags: flags)
        let first = file.areaSettings[Int(area)].firstReachableArea
        if cluster < 0 {
            let time = Int32(cachedTravelTime(portalCache, Int(-cluster)))
            return (time, first + cachedReachability(portalCache, Int(-cluster)))
        }
        var best: UInt16 = 0
        var bestReachability: Int32 = -1
        var reachability: Int32 = 0
        let record = file.clusters[Int(cluster)]
        for offset in 0..<Int(max(0, record.portalCount)) {
            let number = Int(file.portalIndex[Int(record.firstPortal) + offset])
            let toGoal = cachedTravelTime(portalCache, number)
            if toGoal == 0 { continue }
            let areaCache = areaRoutingCache(cluster: cluster, area: file.portals[number].area, flags: flags)
            let slot = Int(clusterAreaNumber(inCluster: cluster, area: area))
            if slot >= record.reachabilityAreaCount { continue }
            let toPortal = cachedTravelTime(areaCache, slot)
            if toPortal == 0 { continue }
            var time = toGoal &+ toPortal
            time = UInt16(truncatingIfNeeded: Int32(time) + routing.portalMaximumTravelTimes[number])
            if let origin {
                reachability = first + cachedReachability(areaCache, slot)
                time &+= areaTravelTime(area, from: origin, to: file.reachabilities[Int(reachability)].start)
            }
            if best == 0 || time < best {
                bestReachability = reachability
                best = time
            }
        }
        guard bestReachability >= 0 else { return nil }
        return (Int32(best), bestReachability)
    }

    /// Returns a reachability by its number (`AAS_ReachabilityFromNum`).
    ///
    /// - Parameter number: The reachability's number.
    /// - Returns: The reachability; all zeros when routing isn't made or the number is out of range.
    public func reachability(_ number: Int32) -> AASReachability {
        guard isInitialized, number >= 0, Int(number) < file.reachabilities.count else {
            return AASReachability(
                area: 0, face: 0, edge: 0, start: .zero, end: .zero, travelType: 0, travelTime: 0)
        }
        return file.reachabilities[Int(number)]
    }

    /// Returns the reachability of an area after a given one, for going through them all
    /// (`AAS_NextAreaReachability`).
    ///
    /// ```swift
    /// var number = world.nextReachability(ofArea: area, after: 0, engine: engine)
    /// while number != 0 { use(number); number = world.nextReachability(ofArea: area, after: number, engine: engine) }
    /// ```
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - number: The last reachability's number, or 0 for the first.
    ///   - engine: Where an area out of range, or a number before the area's first, is printed.
    /// - Returns: The next reachability's number, 0 after the last or on an error.
    public func nextReachability(ofArea area: Int32, after number: Int32, engine: some BotLibraryImport) -> Int32 {
        guard isInitialized else { return 0 }
        guard area > 0, Int(area) < file.areas.count else {
            engine.print(.error, "AAS_NextAreaReachability: areanum \(area) out of range\n")
            return 0
        }
        let settings = file.areaSettings[Int(area)]
        if number == 0 { return settings.firstReachableArea }
        guard number >= settings.firstReachableArea else {
            engine.print(.fatal, "AAS_NextAreaReachability: reachnum < settings->firstreachableara")
            return 0
        }
        let next = number + 1
        return next >= settings.firstReachableArea + settings.reachableAreaCount ? 0 : next
    }

    /// Returns the next reachability that rides a mover with a given model: an elevator whose face is the model, or a
    /// bobbing platform whose face's low 16 bits are (`AAS_NextModelReachability`).
    ///
    /// - Parameters:
    ///   - number: The last reachability's number, or 0 or less to start from the first.
    ///   - model: The mover's model number.
    /// - Returns: The reachability's number, or 0 when there are no more.
    public func nextModelReachability(after number: Int32, model: Int32) -> Int32 {
        let count = Int32(file.reachabilities.count)
        var start = number
        if number <= 0 {
            start = 1
        } else if number >= count {
            return 0
        } else {
            start += 1
        }
        for index in Int(start)..<Int(max(start, count)) {
            let reachability = file.reachabilities[index]
            switch reachability.travel {
            case .elevator where reachability.face == model: return Int32(index)
            case .functionBob where reachability.face & 0xFFFF == model: return Int32(index)
            default: continue
            }
        }
        return 0
    }
}
