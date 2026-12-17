// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotRandomMove`, `BotAIBlocked`, `BotAIPredictObstacles`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Moves a bot a step in a random horizontal direction (`BotRandomMove`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - result: The move's result; it becomes a success in the direction taken.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func randomMove(_ client: Int, result: inout BotMoveResult) throws(EngineError) {
        let angles = Vector3(0, random.fraction() * 360, 0)
        let direction = GameMath.directions(of: angles).forward
        _ = try moveBot(bots.states[client].moveState, direction: direction, speed: 400, type: .walk)
        result.isFailure = false
        result.movementDirection = direction
    }

    /// Handles a bot that an entity blocks: activates what moves it away, or walks around it (`BotAIBlocked`).
    ///
    /// A bot in a solid area moves at random. A bot blocked by a map model it may activate goes for the button
    /// or trigger that moves it; unless it stands on the obstacle or outside the reachability areas, that is all.
    /// Otherwise the bot steps sideways, flipping its side when that fails, and after 0.4 seconds blocked it
    /// drops its nearby or long-term goal so that it chooses again.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - result: The result of the bot's last move.
    ///   - activate: A Boolean value that indicates whether the bot may activate things to clear its way.
    /// - Throws: `EngineError` when the bot library or a later AI node fails.
    mutating func handleBlocking(_ client: Int, result: inout BotMoveResult, activate: Bool) throws(EngineError) {
        guard result.isBlocked else {
            bots.states[client].timers.notBlocked = bots.floatTime
            return
        }
        // Stuck in a solid area: a random direction may get the bot out.
        if result.type == .inSolidArea {
            try randomMove(client, result: &result)
            return
        }
        let information = try botEntityInformation(Int(result.blockingEntity))
        if activate && information.modelIndex > 0 && information.modelIndex <= bots.maximumModelIndex {
            var found = try searchActivateGoal(client, entity: Int(information.number))
            if found.mapEntity != 0 {
                dropUnusedActivateStack(client)
                if !(try isGoingToActivateEntity(client, entity: Int(found.goal.goal.entity))) {
                    _ = try goForActivateGoal(client, found.goal)
                }
                // On top of an obstacle, or outside the reachability areas, the bot still has to walk around.
                if !result.flags.contains(.onTopOfObstacle), try areaReachability(bots.states[client].area) != 0 {
                    return
                }
            } else {
                try enableActivateGoalAreas(&found.goal, enable: true)
            }
        }
        try stepAround(client, result: result)
        let state = bots.states[client]
        if state.timers.notBlocked < bots.floatTime - 0.4 {
            if state.node == .seekNearbyGoal {
                bots.states[client].timers.nearbyGoal = 0
            } else if state.node == .seekLongTermGoal {
                bots.states[client].timers.longTermGoal = 0
            }
        }
    }

    /// Steps a blocked bot sideways, then the other way and back a little when that fails.
    ///
    /// This is the basic obstacle avoidance of `BotAIBlocked`.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - result: The result of the bot's last move, whose direction the bot steps across.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func stepAround(_ client: Int, result: BotMoveResult) throws(EngineError) {
        var forward = Vector3(result.movementDirection.x, result.movementDirection.y, 0)
        // Without a direction, take a random one.
        if forward.normalize() < 0.1 {
            forward = GameMath.directions(of: Vector3(0, 360 * random.fraction(), 0)).forward
        }
        var sideways = forward.cross(Vector3(0, 0, 1))
        if bots.states[client].flags.contains(.avoidRight) { sideways = -sideways }
        let moveState = bots.states[client].moveState
        // id would try crouching straight on first, but its move type is always walking.
        if !(try moveBot(moveState, direction: sideways, speed: 400, type: .walk)) {
            bots.states[client].flags.formSymmetricDifference(.avoidRight)
            sideways += forward * -1
            _ = try moveBot(moveState, direction: sideways, speed: 400, type: .walk)
        }
    }

    /// Forgets a bot's activate stack when the goal on top of it is no longer in use, as id's callers of
    /// `BotGetActivateGoal` do (`bs->activatestack = NULL`).
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    mutating func dropUnusedActivateStack(_ client: Int) {
        if let top = bots.states[client].topActivateGoal, !top.isInUse { bots.states[client].activateStack = nil }
    }

    /// Looks along a bot's route to a goal for a mover in the way, and sends the bot to what opens it; returns
    /// whether it went (`BotAIPredictObstacles`).
    ///
    /// The route is predicted when the goal's area changes and at most every six seconds otherwise, at most 100
    /// areas or ten seconds ahead, with `bot_predictobstacles` on.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - goal: The goal the bot is going to.
    /// - Returns: `true` if the bot went for an activate goal; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library or a later AI node fails.
    mutating func predictObstacles(_ client: Int, goal: BotGoal) throws(EngineError) -> Bool {
        guard bots.variables.predictObstacles.integer != 0 else { return false }
        let now = bots.floatTime
        // Predict when the goal changes, and at regular times.
        let previous = bots.states[client]
        if previous.predictObstaclesGoalArea == goal.area && previous.timers.predictObstacles > now - 6 { return false }
        bots.states[client].predictObstaclesGoalArea = goal.area
        bots.states[client].timers.predictObstacles = now
        let state = bots.states[client]
        let stopEvents: AASRouteStopEvents = [.useTravelType, .enterContents]
        let route = try predictRoute(
            from: state.area, origin: state.origin, to: goal.area, travelFlags: state.travelFlags, maximumAreas: 100,
            maximumTime: 1000, stopEvents: stopEvents.rawValue, stopContents: AASAreaContents.mover.rawValue,
            stopTravelFlags: AASRouteFlags.bridge.rawValue, stopArea: 0)
        // The bot will run into a mover (this needs areas from bspc 2.1 or later).
        guard route.stopEvent.contains(.enterContents), route.endContents.contains(.mover) else { return false }
        let model = route.endContents.modelNumber
        guard model != 0 else { return false }
        let entity = try modelBounds(model: model, entityType: EntityType.mover.rawValue, contents: 0).entity
        guard entity != 0 else { return false }
        // The search checks whether the door is open already.
        var found = try searchActivateGoal(client, entity: Int(entity))
        guard found.mapEntity != 0 else { return false }
        dropUnusedActivateStack(client)
        if !(try isGoingToActivateEntity(client, entity: Int(found.goal.goal.entity))) {
            _ = try goForActivateGoal(client, found.goal)
            return true
        }
        try enableActivateGoalAreas(&found.goal, enable: true)
        return false
    }
}
