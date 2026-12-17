// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3BotLibrary

extension AASReplay {
    /// The travel flags a query draws from, the default most often (`routeFlags`, `Reference/id/bots_routing.c`).
    static let routeFlags: [AASRouteFlags] = [
        .default, .default, .default, .default, AASRouteFlags.default.union([.rocketJump, .bfgJump, .grappleHook]),
        [.walk, .crouch, .air], AASRouteFlags.default.subtracting(.jumpPad),
        AASRouteFlags.default.union([.lava, .slime, .doNotEnter]),
    ]

    /// Runs one of the routing verbs of `Reference/id/bots_routing.c`, writing the rows the C file writes.
    ///
    /// The routing variables are read from the library's before each frame, as `AAS_InitRouting` (`be_aas_route.c`)
    /// reads `max_routingcache` when the first frame after a load makes the routing.
    ///
    /// - Parameter step: The step: `routeframe` with a time, `routetables`, `routestats`, or a drawing verb with a
    ///   seed and a count.
    /// - Returns: `true` if the step was a routing verb; otherwise, `false`.
    mutating func runRouting(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "routeframe":
            world.routingVariables = AASRoutingVariables(variables: &variables)
            write(["routeframe", String(world.startFrame(time: step.field(0).floatPrefix, engine: engine).rawValue)])
            write(["initialized", world.isInitialized ? "1" : "0"])
            return true
        case "routetables":
            writeRoutingTables()
            return true
        case "routestats":
            writeRoutingStatistics()
            return true
        default: break
        }
        let verbs: [String: (inout Self, inout AASDraws) -> Void] = [
            "routes": { $0.route(&$1) }, "predicts": { $0.predict(&$1) }, "altroutes": { $0.alternativeRoute(&$1) },
            "hides": { $0.hide(&$1) }, "bestareas": { $0.bestArea(&$1) }, "randomgoals": { $0.randomGoal(&$1) },
            "reachwalk": { $0.reachabilityWalk(&$1) }, "jumppads": { $0.jumpPad(&$1) },
            "enableareas": { $0.enableArea(&$1) },
        ]
        guard let verb = verbs[step.verb] else { return false }
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: step.number(0)))
        for _ in 0..<step.number(1) { verb(&self, &draws) }
        if step.verb == "bestareas" {
            write(["reachindex", String(world.reachabilityAreaIndex(at: nil, engine: engine))])
        } else if step.verb == "reachwalk" {
            writeModelReachabilities()
        }
        return true
    }

    /// Asks for a route from a point or an area to an area, with the start's origin and without it (`Routes`).
    ///
    /// - Parameter draws: The step's draws.
    private mutating func route(_ draws: inout AASDraws) {
        let (start, origin) = draws.start(in: world, engine: engine)
        let goal = draws.area(in: world)
        let flags = Self.routeFlags[draws.choice(8)]
        let found = world.route(fromArea: start, origin: origin, toArea: goal, flags: flags, engine: engine)
        var row = ["route", String(start), String(goal), Self.hex(flags.rawValue), origin.spacedBits]
        if let found {
            let number = Int(found.reachability)
            let area =
                number > 0 && number < world.file.reachabilities.count ? world.file.reachabilities[number].area : 0
            row += ["1", String(found.travelTime), String(found.reachability), String(area)]
        } else {
            row.append("0")
        }
        row.append(String(world.travelTime(fromArea: start, origin: nil, toArea: goal, flags: flags, engine: engine)))
        write(row)
    }

    /// Predicts a route with stop events, limits and a stop area drawn at random (`Predicts`).
    ///
    /// - Parameter draws: The step's draws.
    private mutating func predict(_ draws: inout AASDraws) {
        let contents: [AASAreaContents] = [[.lava, .slime], .water, [.jumpPad, .teleporter], .clusterPortal]
        let stopFlags: [AASRouteFlags] = [.jump, [.water, .slime], [.teleport, .jumpPad], .elevator]
        let (start, origin) = draws.start(in: world, engine: engine)
        let goal = draws.area(in: world)
        let flags = Self.routeFlags[draws.choice(8)]
        let events = AASRouteStopEvents(rawValue: Int32(draws.choice(16)) & ~AASRouteStopEvents.noRoute.rawValue)
        let maximumAreas = draws.choice(3) != 0 ? 0 : Int32(1 + draws.choice(20))
        let maximumTime = draws.choice(3) != 0 ? 0 : Int32(50 + draws.choice(2000))
        let stopContents = contents[draws.choice(4)]
        let stopFlag = stopFlags[draws.choice(4)]
        let stopArea = draws.area(in: world)
        let (found, route) = world.predictRoute(
            fromArea: start, origin: origin, toArea: goal, flags: flags, maximumAreas: maximumAreas,
            maximumTime: maximumTime, stopEvents: events, stopContents: stopContents, stopFlags: stopFlag,
            stopArea: stopArea, engine: engine)
        write([
            "predict", String(start), String(goal), Self.hex(flags.rawValue), Self.hex(events.rawValue),
            String(maximumAreas), String(maximumTime), Self.hex(stopContents.rawValue), Self.hex(stopFlag.rawValue),
            String(stopArea), found ? "1" : "0", route.endPosition.spacedBits, String(route.endArea),
            Self.hex(route.stopEvent.rawValue), Self.hex(route.endContents.rawValue),
            Self.hex(route.endTravelFlags.rawValue), String(route.areaCount), String(route.time),
        ])
    }

    /// Asks for at most eight alternative route goals of kinds drawn at random (`AlternativeRoutes`).
    ///
    /// - Parameter draws: The step's draws.
    private mutating func alternativeRoute(_ draws: inout AASDraws) {
        let (start, origin) = draws.start(in: world, engine: engine)
        let goal = draws.area(in: world)
        let flags = Self.routeFlags[draws.choice(8)]
        let kinds = AASAlternativeRouteKinds(rawValue: Int32(1 + draws.choice(7)))
        let goals = world.alternativeRouteGoals(
            from: origin, area: start, toArea: goal, flags: flags, maximum: 8, kinds: kinds, engine: engine)
        write(
            [
                "altroute", String(start), String(goal), Self.hex(flags.rawValue), String(kinds.rawValue),
                String(goals.count),
            ]
                + goals.map {
                    "\($0.area) \($0.startTravelTime) \($0.goalTravelTime) \($0.extraTravelTime) \($0.origin.spacedBits)"
                })
    }

    /// Asks for the nearest area to hide in from an enemy (`Hides`).
    ///
    /// - Parameter draws: The step's draws.
    private mutating func hide(_ draws: inout AASDraws) {
        let (area, origin) = draws.start(in: world, engine: engine)
        let (enemyArea, enemyOrigin) = draws.start(in: world, engine: engine)
        let flags = Self.routeFlags[draws.choice(8)]
        let hiding = world.nearestHideArea(
            from: origin, area: area, enemyOrigin: enemyOrigin, enemyArea: enemyArea, flags: flags)
        write(["hide", String(area), String(enemyArea), Self.hex(flags.rawValue), String(hiding)])
    }

    /// Writes the counts of the routing tables and a CRC-32 of each, in id's order (`Tables`).
    private mutating func writeRoutingTables() {
        var links = CRC32()
        var times = CRC32()
        var portals = CRC32()
        var passes = CRC32()
        var flags = CRC32()
        let routing = world.routing
        for area in world.file.areas.indices {
            for link in routing.reversedLinks[area] { links.update(with: Self.words([link.reachability, link.area])) }
            flags.update(with: Self.words([world.contentsTravelFlags(ofArea: Int32(area)).rawValue]))
        }
        times.update(with: Self.words(routing.areaTravelTimes.map { Int32($0) }))
        portals.update(with: Self.words(routing.portalMaximumTravelTimes))
        for (first, count) in routing.reachabilityAreas {
            passes.update(with: Self.words([Int32(count)] + routing.reachabilityAreaIndex[first..<first + count]))
        }
        flags.update(with: Self.words((0..<32).map { world.travelFlag(forType: $0).rawValue }))
        let linkCount = routing.reversedLinks.reduce(0) { $0 + $1.count }
        let passCount = routing.reachabilityAreas.reduce(0) { $0 + $1.count }
        write([
            "routetables", String(linkCount), links.value.eightHexadecimalDigits, String(routing.areaTravelTimes.count),
            times.value.eightHexadecimalDigits, String(world.file.portals.count), portals.value.eightHexadecimalDigits,
            String(passCount), passes.value.eightHexadecimalDigits, flags.value.eightHexadecimalDigits,
        ])
    }

    /// Writes the floods run so far and the caches held: how many of each kind, and how many travel times they
    /// hold (`Statistics`).
    private mutating func writeRoutingStatistics() {
        let caches = world.routing.caches.compactMap(\.self)
        let statistics = world.routing.statistics
        write([
            "routestats", String(statistics.areaCacheUpdates), String(statistics.portalCacheUpdates),
            String(statistics.frameUpdates), String(caches.count(where: { !$0.isPortal })),
            String(caches.count(where: \.isPortal)),
            String(caches.reduce(0) { $0 + $1.travelTimes.count }),
        ])
    }

    /// Returns 32-bit numbers as their bytes, the lowest of each first, as the capture's `CrcInt` reads them.
    ///
    /// - Parameter values: The numbers.
    /// - Returns: The bytes.
    static func words(_ values: some Sequence<Int32>) -> [UInt8] {
        values.flatMap { value in (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
    }

    /// Returns a number as C's `%x` writes it: lower-case hexadecimal digits of its 32 bits, without leading zeros.
    ///
    /// ```swift
    /// AASReplay.hex(255)  // "ff"
    /// ```
    ///
    /// - Parameter value: The number.
    /// - Returns: The digits.
    static func hex(_ value: Int32) -> String { String(UInt32(bitPattern: value), radix: 16) }
}

extension AASDraws {
    /// Returns an area other than the dummy (`RandomArea`).
    ///
    /// - Parameter world: The system.
    /// - Returns: The area's number.
    mutating func area(in world: AASWorld) -> Int32 { Int32(1 + choice(world.file.areas.count - 1)) }

    /// Returns a start for a route: a point drawn until it is in an area, or an area's centre (`RandomStart`).
    ///
    /// - Parameters:
    ///   - world: The system.
    ///   - engine: Where the system prints.
    /// - Returns: The start's area, a random one when the point is in none, and its origin.
    mutating func start(in world: AASWorld, engine: CollisionBotImport) -> (area: Int32, origin: Vector3) {
        if choice(2) != 0 {
            let origin = openPoint(in: world, engine: engine)
            let area = world.areaNumber(at: origin, engine: engine)
            return (area != 0 ? area : self.area(in: world), origin)
        }
        let area = self.area(in: world)
        return (area, world.file.areas[Int(area)].center)
    }
}
