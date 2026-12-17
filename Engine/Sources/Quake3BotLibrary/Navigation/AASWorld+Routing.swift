// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_route.c (`AAS_InitRouting`, `AAS_FreeRoutingCaches`, `AAS_ClusterAreaNum`,
// `AAS_InitTravelFlagFromType`, `AAS_TravelFlagForType`, `AAS_GetAreaContentsTravelFlags`,
// `AAS_AreaContentsTravelFlags`, `AAS_InitRoutingUpdate`, `AAS_CreateReversedReachability`, `AAS_AreaTravelTime`,
// `AAS_CalculateAreaTravelTimes`, `AAS_PortalMaxTravelTime`, `AAS_InitPortalMaxTravelTimes`,
// `AAS_InitReachabilityAreas`, `AAS_InitClusterAreaCache`, `AAS_InitPortalCache`)

public import Quake3Foundation

extension AASWorld {
    /// Makes the routing tables of the loaded map and empties the caches (`AAS_InitRouting`).
    ///
    /// In id's order: the flag of each travel type, the flags of each area's contents, the flood's scratch records,
    /// the reversed reachabilities, the empty caches, the travel times through each area, the longest time through
    /// each portal and the areas each reachability passes through. The counts of ``AASRouting/statistics`` start
    /// again. id's code then read `maps/<name>.rcd` if there was one; the port never reads it (see
    /// `Reference/DIFFERENCES.md`), so its caches are always filled by queries.
    ///
    /// ```swift
    /// world.initializeRouting(engine: engine)
    /// ```
    ///
    /// - Parameter engine: Where warnings are printed, and what the reachabilities' paths are traced through.
    mutating func initializeRouting(engine: some BotLibraryImport) {
        let reachabilityAreaCount = routing.reachabilityAreaCount
        routing = AASRouting()
        routing.reachabilityAreaCount = reachabilityAreaCount
        routing.travelFlagForType = Self.travelFlagsForTypes()
        routing.areaContentsTravelFlags = file.areaSettings.indices.map {
            Self.contentsTravelFlags(file.areaSettings[$0])
        }
        let largestCluster = file.clusters.map(\.reachabilityAreaCount).max() ?? 0
        routing.areaUpdates = Array(repeating: AASRoutingUpdate(), count: Int(max(0, largestCluster)))
        routing.portalUpdates = Array(repeating: AASRoutingUpdate(), count: file.portals.count + 1)
        routing.hideUpdates = Array(repeating: AASRoutingUpdate(), count: file.areas.count)
        routing.hideTravelTimes = Array(repeating: 0, count: file.areas.count)
        makeReversedLinks(engine: engine)
        routing.clusterAreaCaches = file.clusters.map { Array(repeating: [], count: Int(max(0, $0.areaCount))) }
        routing.portalCaches = Array(repeating: [], count: file.areas.count)
        makeAreaTravelTimes()
        routing.portalMaximumTravelTimes = file.portals.map { portalMaximumTravelTime(through: $0.area) }
        makeReachabilityAreas(engine: engine)
    }

    /// Throws away the routing tables and every cache (`AAS_FreeRoutingCaches`).
    ///
    /// id's code freed them before a map loads; here the whole routing value goes, so nothing of one map's routing
    /// reaches the next (audit A14.2).
    mutating func freeRouting() {
        let reachabilityAreaCount = routing.reachabilityAreaCount
        routing = AASRouting()
        routing.reachabilityAreaCount = reachabilityAreaCount
    }

    /// Returns the number of an area in a cluster: its own number there, or for a portal its number on the side
    /// of the cluster (`AAS_ClusterAreaNum`).
    ///
    /// - Parameters:
    ///   - cluster: The cluster, which must hold the area or have it as a portal.
    ///   - area: The area.
    /// - Returns: The area's number in the cluster.
    func clusterAreaNumber(inCluster cluster: Int32, area: Int32) -> Int32 {
        let settings = file.areaSettings[Int(area)]
        guard settings.cluster <= 0 else { return settings.clusterAreaNumber }
        let portal = file.portals[Int(-settings.cluster)]
        return portal.frontCluster != cluster ? portal.backClusterAreaNumber : portal.frontClusterAreaNumber
    }

    /// Returns the flag of a travel type, which routing compares with the flags a route may use
    /// (`AAS_TravelFlagForType`).
    ///
    /// As in id's code, the team bits of the type are never read: the flags start at 0 before they are tested.
    ///
    /// ```swift
    /// world.travelFlag(forType: reachability.travelType)  // .walk for a walk
    /// ```
    ///
    /// - Parameter type: A reachability's travel type, with its team bits.
    /// - Returns: The type's flag, or ``AASRouteFlags/invalid`` for a type out of range or before routing is made.
    public func travelFlag(forType type: Int32) -> AASRouteFlags {
        let travel = Int(type & AASTravel.mask)
        guard travel < routing.travelFlagForType.count else { return .invalid }
        return routing.travelFlagForType[travel]
    }

    /// Returns the flags of what fills an area, which a route must be allowed to pass through
    /// (`AAS_AreaContentsTravelFlags`).
    ///
    /// - Parameter area: The area, which must exist.
    /// - Returns: Its flags: one of water, slime, lava or air, then do-not-enter, the team flags and bridge.
    public func contentsTravelFlags(ofArea area: Int32) -> AASRouteFlags {
        routing.areaContentsTravelFlags.indices.contains(Int(area))
            ? routing.areaContentsTravelFlags[Int(area)] : Self.contentsTravelFlags(file.areaSettings[Int(area)])
    }

    /// Returns the time it takes to cross an area from one point to another, in hundredths of a second
    /// (`AAS_AreaTravelTime`).
    ///
    /// The distance is scaled by 1.3 in an area where a player can only crouch, by 1 where it swims, and by
    /// 0.33 elsewhere, in single precision as id's `float` was; it is cut to a whole number, at least 1, and kept
    /// in 16 bits.
    ///
    /// ```swift
    /// let time = world.areaTravelTime(area, from: origin, to: reachability.start)
    /// ```
    ///
    /// - Parameters:
    ///   - area: The area crossed.
    ///   - start: Where the crossing starts.
    ///   - end: Where it ends.
    /// - Returns: The time, at least 1.
    public func areaTravelTime(_ area: Int32, from start: Vector3, to end: Vector3) -> UInt16 {
        var distance = (start - end).length
        if isCrouchArea(area) {
            distance *= 1.3
        } else if !isSwimArea(area) {
            distance *= 0.33
        }
        let whole = Self.truncatedInt32(distance)
        return UInt16(truncatingIfNeeded: whole <= 0 ? 1 : whole)
    }

    /// Returns a `float` converted to `int` as id's arm64 build converts it: towards zero, held at the ends of the
    /// range, 0 for not-a-number.
    ///
    /// ```swift
    /// AASWorld.truncatedInt32(-2.7)  // -2
    /// ```
    ///
    /// - Parameter value: The number.
    /// - Returns: The whole number.
    static func truncatedInt32(_ value: Float) -> Int32 {
        guard !value.isNaN else { return 0 }
        if value >= 2_147_483_648 { return .max }
        if value <= -2_147_483_648 { return .min }
        return Int32(value)
    }

    /// Returns the flag of each travel type, ``AASRouteFlags/invalid`` for the types no reachability has
    /// (`AAS_InitTravelFlagFromType`).
    ///
    /// - Returns: The flags, indexed by travel type.
    private static func travelFlagsForTypes() -> [AASRouteFlags] {
        var flags = Array(repeating: AASRouteFlags.invalid, count: AASRouting.travelTypeCount)
        let pairs: [(AASTravel, AASRouteFlags)] = [
            (.invalid, .invalid), (.walk, .walk), (.crouch, .crouch), (.barrierJump, .barrierJump), (.jump, .jump),
            (.ladder, .ladder), (.walkOffLedge, .walkOffLedge), (.swim, .swim), (.waterJump, .waterJump),
            (.teleport, .teleport), (.elevator, .elevator), (.rocketJump, .rocketJump), (.bfgJump, .bfgJump),
            (.grappleHook, .grappleHook), (.doubleJump, .doubleJump), (.rampJump, .rampJump),
            (.strafeJump, .strafeJump), (.jumpPad, .jumpPad), (.functionBob, .functionBob),
        ]
        for (travel, flag) in pairs { flags[Int(travel.rawValue)] = flag }
        return flags
    }

    /// Returns the flags of what fills an area (`AAS_GetAreaContentsTravelFlags`).
    ///
    /// - Parameter settings: The area's settings.
    /// - Returns: Water, slime, lava or else air; then do-not-enter, the team flags and bridge where they apply.
    private static func contentsTravelFlags(_ settings: AASAreaSettings) -> AASRouteFlags {
        let contents = settings.contents
        var flags: AASRouteFlags =
            contents.contains(.water)
            ? .water : contents.contains(.slime) ? .slime : contents.contains(.lava) ? .lava : .air
        if contents.contains(.doNotEnter) { flags.insert(.doNotEnter) }
        if contents.contains(.notTeam1) { flags.insert(.notTeam1) }
        if contents.contains(.notTeam2) { flags.insert(.notTeam2) }
        if settings.flags.contains(.bridge) { flags.insert(.bridge) }
        return flags
    }

    /// Makes each area's list of the reachabilities that lead into it (`AAS_CreateReversedReachability`).
    ///
    /// Only the first 128 reachabilities of an area are used, with a warning for an area that has 128 or more. id's
    /// lists put each new link first, so each list here is in the reverse of the order the links are made.
    ///
    /// - Parameter engine: Where the warnings are printed.
    private mutating func makeReversedLinks(engine: some BotLibraryImport) {
        var links = Array(repeating: [AASReversedLink](), count: file.areas.count)
        for area in file.areaSettings.indices.dropFirst() {
            let settings = file.areaSettings[area]
            if settings.reachableAreaCount >= Int32(AASRouting.maximumReachabilitiesPerArea) {
                engine.print(.warning, "area \(area) has more than 128 reachabilities\n")
            }
            let count = min(Int(settings.reachableAreaCount), AASRouting.maximumReachabilitiesPerArea)
            for offset in 0..<max(0, count) {
                let number = settings.firstReachableArea + Int32(offset)
                let destination = Int(file.reachabilities[Int(number)].area)
                links[destination].append(AASReversedLink(reachability: number, area: Int32(area)))
            }
        }
        routing.reversedLinks = links.map { $0.reversed() }
    }

    /// Works out the travel time inside each area from where each way in ends to where each way out starts
    /// (`AAS_CalculateAreaTravelTimes`).
    private mutating func makeAreaTravelTimes() {
        var times: [UInt16] = []
        var rowStart = Array(repeating: 0, count: file.reachabilities.count)
        for area in file.areaSettings.indices {
            let settings = file.areaSettings[area]
            let incoming = routing.reversedLinks[area]
            for offset in 0..<Int(max(0, settings.reachableAreaCount)) {
                let number = Int(settings.firstReachableArea) + offset
                rowStart[number] = times.count
                let start = file.reachabilities[number].start
                for link in incoming {
                    let end = file.reachabilities[Int(link.reachability)].end
                    times.append(areaTravelTime(Int32(area), from: end, to: start))
                }
            }
        }
        routing.areaTravelTimes = times
        routing.travelTimeRowStart = rowStart
    }

    /// Returns the longest of the travel times inside a portal's area (`AAS_PortalMaxTravelTime`).
    ///
    /// - Parameter area: The portal's area.
    /// - Returns: The longest time, 0 when the area has no ways in or out.
    private func portalMaximumTravelTime(through area: Int32) -> Int32 {
        let settings = file.areaSettings[Int(area)]
        let width = routing.reversedLinks[Int(area)].count
        var longest: Int32 = 0
        for offset in 0..<Int(max(0, settings.reachableAreaCount)) {
            let start = routing.travelTimeRowStart[Int(settings.firstReachableArea) + offset]
            for time in routing.areaTravelTimes[start..<start + width] { longest = max(longest, Int32(time)) }
        }
        return longest
    }

    /// Finds the areas the paths of barrier jumps, water jumps, ledges and grapples pass through
    /// (`AAS_InitReachabilityAreas`).
    ///
    /// A barrier or water jump is traced straight up from its start to its end's height, a walk off a ledge straight
    /// down from its start's height to its end, a grapple from start to end; at most 32 areas each. Other kinds pass
    /// through none.
    ///
    /// - Parameter engine: Where a trace's overflow is printed.
    private mutating func makeReachabilityAreas(engine: some BotLibraryImport) {
        var runs: [(first: Int, count: Int)] = []
        var index: [Int32] = []
        for reachability in file.reachabilities {
            var start = reachability.start
            var end = reachability.end
            switch reachability.travel {
            case .barrierJump, .waterJump: end = Vector3(start.x, start.y, end.z)
            case .walkOffLedge: start = Vector3(end.x, end.y, start.z)
            case .grappleHook: break
            default:
                runs.append((index.count, 0))
                continue
            }
            let areas = traceAreas(from: start, to: end, maximum: AASRouting.maximumPassAreas, engine: engine)
            runs.append((index.count, areas.count))
            index += areas.map(\.area)
        }
        routing.reachabilityAreas = runs
        routing.reachabilityAreaIndex = index
    }
}
