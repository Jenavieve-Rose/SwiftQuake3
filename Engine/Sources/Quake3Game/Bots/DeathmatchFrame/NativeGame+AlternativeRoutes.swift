// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotAlternateRoute`, `BotGetAlternateRouteGoal`, `BotSetupAlternativeRouteGoals`,
// `BotSetEntityNumForGoalWithModel`, `BotSetEntityNumForGoal`, `BotGoalForBSPEntity`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns the goal a bot heads for: its alternative route goal until it reaches it, then `goal`
    /// (`BotAlternateRoute`).
    ///
    /// The alternative route goal counts as reached once the bot is less than 0.2 seconds of travel from it.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - goal: The bot's real goal.
    /// - Returns: The alternative route goal, or `goal` when the bot has none or reached it.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func alternateRoute(_ client: Int, goal: BotGoal) throws(EngineError) -> BotGoal {
        let state = bots.states[client]
        let alternative = state.team.alternativeRouteGoal
        guard alternative.area != 0 else { return goal }
        if state.team.reachedAlternativeRouteGoalTime != 0 { return goal }
        let time = try areaTravelTime(
            from: state.area, origin: state.origin, to: alternative.area, travelFlags: state.travelFlags)
        if time != 0 && time < 20 { bots.states[client].team.reachedAlternativeRouteGoalTime = bots.floatTime }
        return alternative
    }

    /// Picks a random alternative route goal towards a team's base for a bot; returns whether the team has any
    /// (`BotGetAlternateRouteGoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - base: The team whose base the route leads to, `TEAM_RED` (1) for red and anything else for blue.
    /// - Returns: `true` if the bot has a new alternative route goal; otherwise, `false`.
    /// - Throws: Nothing at present; the signature matches the other route calls.
    mutating func takeAlternateRouteGoal(_ client: Int, base: Int32) throws(EngineError) -> Bool {
        let goals = base == Team.red.rawValue ? bots.redAlternativeRouteGoals : bots.blueAlternativeRouteGoals
        guard !goals.isEmpty else { return false }
        var index = Int(Int32(truncating: random.fraction() * Float(goals.count)))
        if index >= goals.count { index = goals.count - 1 }
        var goal = BotGoal()
        goal.area = goals[index].area
        goal.origin = goals[index].origin
        goal.mins = Vector3(-8, -8, -8)
        goal.maxs = Vector3(8, 8, 8)
        bots.states[client].team.alternativeRouteGoal = goal
        bots.states[client].team.reachedAlternativeRouteGoalTime = 0
        return true
    }

    /// Marks the alternative route goals as set up (`BotSetupAlternativeRouteGoals`).
    ///
    /// Only Team Arena's modes make the goals (Phase 17), so outside them the lists stay empty and bots never
    /// take an alternative route.
    ///
    /// - Throws: Nothing at present; the signature matches the other route calls.
    mutating func setUpAlternativeRouteGoals() throws(EngineError) {
        if bots.areAlternativeRouteGoalsSetUp { return }
        bots.areAlternativeRouteGoalsSetUp = true
    }

    /// Gives a goal the number of the game entity of a type and model within ten units of it
    /// (`BotSetEntityNumForGoalWithModel`).
    ///
    /// The goal keeps its entity when none is that close.
    ///
    /// - Parameters:
    ///   - goal: The goal whose ``Quake3BotLibrary/BotGoal/entity`` is set.
    ///   - entityType: The `ET_*` type the entity must have, or 0 for any.
    ///   - modelName: The model's path, registered when the level doesn't use it yet (`G_ModelIndex`).
    /// - Throws: `EngineError.drop` when the model can't be registered.
    mutating func setEntityNumber(of goal: inout BotGoal, entityType: Int32, modelName: String) throws(EngineError) {
        let model = try modelIndex(modelName)
        for number in 0..<level.entityCount {
            let entity = entities[number]
            if !entity.isInUse { continue }
            if entityType != 0 && entity.state.entityType != entityType { continue }
            if entity.state.modelIndex != model { continue }
            let offset = goal.origin - entity.state.origin
            if offset.dot(offset) < 10 * 10 {
                goal.entity = Int32(number)
                return
            }
        }
    }

    /// Gives a goal the number of a game entity within ten units of it (`BotSetEntityNumForGoal`).
    ///
    /// id skips the entities whose class matches `className` instead of the others; the port keeps that, since
    /// only Team Arena's obelisks use the call.
    ///
    /// - Parameters:
    ///   - goal: The goal whose ``Quake3BotLibrary/BotGoal/entity`` is set.
    ///   - className: The class name id compares, ignoring case.
    /// - Throws: Nothing at present; the signature matches the other route calls.
    func setEntityNumber(of goal: inout BotGoal, className: String) throws(EngineError) {
        for number in 0..<level.entityCount {
            let entity = entities[number]
            if !entity.isInUse { continue }
            if let name = entity.classname, name.matchesIgnoringCase(className) { continue }
            let offset = goal.origin - entity.state.origin
            if offset.dot(offset) < 10 * 10 {
                goal.entity = Int32(number)
                return
            }
        }
    }

    /// Returns a goal at the first map entity of a class, in the area just under or over its origin
    /// (`BotGoalForBSPEntity`).
    ///
    /// - Parameter className: The class name, matched exactly.
    /// - Returns: The goal, or `nil` when no such entity has an origin with an area within 32 units.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func goal(forMapEntityClass className: String) throws(EngineError) -> BotGoal? {
        var mapEntity = try nextMapEntity(after: 0)
        while mapEntity != 0 {
            if let value = try mapEntityValue(mapEntity, key: "classname", capacity: Self.infoStringCapacity),
                value == className
            {
                guard let origin = try mapEntityVector(mapEntity, key: "origin") else { return nil }
                let areas = try traceAreas(
                    from: origin - Vector3(0, 0, 32), to: origin + Vector3(0, 0, 32), capacity: 10
                ).areas
                guard let area = areas.first else { return nil }
                var goal = BotGoal()
                goal.origin = origin
                goal.area = area
                return goal
            }
            mapEntity = try nextMapEntity(after: mapEntity)
        }
        return nil
    }
}
