// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the routing and movement-prediction calls of `trap_AAS_*`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Returns the number of reachabilities that leave an area (`trap_AAS_AreaReachability`).
    ///
    /// - Parameter area: The area.
    /// - Returns: The number, 0 for an area a bot can't route from.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func areaReachability(_ area: Int32) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.reachabilityCount(ofArea: area, engine: world)
        }
    }

    /// Returns the travel time from a point in an area to a goal area (`trap_AAS_AreaTravelTimeToGoalArea`).
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: The start point.
    ///   - goalArea: The goal area.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    /// - Returns: The time in hundredths of a second, or 0 when there is no route.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func areaTravelTime(from area: Int32, origin: Vector3, to goalArea: Int32, travelFlags: Int32)
        throws(EngineError) -> Int32
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.travelTime(
                fromArea: area, origin: origin, toArea: goalArea, flags: AASRouteFlags(rawValue: travelFlags),
                engine: world)
        }
    }

    /// Switches an area on or off for routing, or asks whether it is on (`trap_AAS_EnableRoutingArea`).
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - enable: 1 to switch it on, 0 off, -1 to only ask.
    /// - Returns: 1 if the area was on before; otherwise, 0.
    /// - Throws: `EngineError` when the library is already in use.
    @discardableResult
    mutating func enableRoutingArea(_ area: Int32, enable: Int32) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.enableRoutingArea(area, enable: enable, engine: world) ? 1 : 0
        }
    }

    /// Returns the goals of the routes from one place to another that go other ways than the shortest
    /// (`trap_AAS_AlternativeRouteGoals`).
    ///
    /// - Parameters:
    ///   - start: The start point.
    ///   - startArea: The start area.
    ///   - goal: The goal point.
    ///   - goalArea: The goal area.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    ///   - capacity: The most goals to return.
    ///   - kinds: Which alternative routes to look for, `ALTROUTEGOAL_*` bits.
    /// - Returns: The goals.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func alternativeRouteGoals(
        from start: Vector3, startArea: Int32, to goal: Vector3, goalArea: Int32, travelFlags: Int32,
        capacity: Int, kinds: Int32
    ) throws(EngineError) -> [AASAlternativeRouteGoal] {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.alternativeRouteGoals(
                from: start, area: startArea, toArea: goalArea, flags: AASRouteFlags(rawValue: travelFlags),
                maximum: capacity, kinds: AASAlternativeRouteKinds(rawValue: kinds), engine: world)
        }
    }

    /// Follows the route from an area towards a goal area until something it is told to stop at
    /// (`trap_AAS_PredictRoute`).
    ///
    /// - Parameters:
    ///   - area: The start area.
    ///   - origin: The start point.
    ///   - goalArea: The goal area.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    ///   - maximumAreas: The most areas to follow.
    ///   - maximumTime: The longest travel time to follow, in hundredths of a second.
    ///   - stopEvents: What to stop at, `RSE_*` bits.
    ///   - stopContents: The area contents to stop in.
    ///   - stopTravelFlags: The travel types to stop at.
    ///   - stopArea: The area to stop in.
    /// - Returns: Where and why the route stopped.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func predictRoute(
        from area: Int32, origin: Vector3, to goalArea: Int32, travelFlags: Int32, maximumAreas: Int32,
        maximumTime: Int32, stopEvents: Int32, stopContents: Int32, stopTravelFlags: Int32, stopArea: Int32
    ) throws(EngineError) -> AASPredictedRoute {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.predictRoute(
                fromArea: area, origin: origin, toArea: goalArea, flags: AASRouteFlags(rawValue: travelFlags),
                maximumAreas: maximumAreas, maximumTime: maximumTime,
                stopEvents: AASRouteStopEvents(rawValue: stopEvents),
                stopContents: AASAreaContents(rawValue: stopContents),
                stopFlags: AASRouteFlags(rawValue: stopTravelFlags),
                stopArea: stopArea, engine: world
            ).1
        }
    }

    /// Returns `true` if a point is in water deep enough to swim in; otherwise, `false` (`trap_AAS_Swimming`).
    ///
    /// - Parameter origin: The point.
    /// - Returns: `true` in water, slime or lava deep enough; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func isSwimming(at origin: Vector3) throws(EngineError) -> Bool {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.isSwimming(origin, engine: world)
        }
    }

    /// Predicts a client's movement under a fixed command (`trap_AAS_PredictClientMovement`).
    ///
    /// - Parameters:
    ///   - entity: The client's entity.
    ///   - origin: The start point.
    ///   - presence: How the client stands, a `PRESENCE_*` number.
    ///   - isOnGround: Whether it starts on the ground.
    ///   - velocity: Its start velocity.
    ///   - commandMove: The movement of the command.
    ///   - commandFrames: The frames the command lasts.
    ///   - maximumFrames: The most frames to predict.
    ///   - frameTime: The length of a frame, in seconds.
    ///   - stopEvents: What to stop at, `SE_*` bits.
    ///   - stopArea: The area to stop in.
    /// - Returns: Where and why the movement stopped.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func predictClientMovement(
        entity: Int, origin: Vector3, presence: Int32, isOnGround: Bool, velocity: Vector3, commandMove: Vector3,
        commandFrames: Int32, maximumFrames: Int32, frameTime: Float, stopEvents: Int32, stopArea: Int32
    ) throws(EngineError) -> AASClientMove {
        let move = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.predictClientMovement(
                entity: Int32(entity), origin: origin, presence: AASPresence(rawValue: presence),
                isOnGround: isOnGround,
                velocity: velocity, commandMove: commandMove, commandFrames: commandFrames,
                maximumFrames: maximumFrames,
                frameTime: frameTime, stopEvents: AASStopEvents(rawValue: stopEvents), stopArea: stopArea,
                visualize: false,
                engine: world)
        }
        return move ?? AASClientMove()
    }
}
