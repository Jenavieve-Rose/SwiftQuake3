// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotGetActivateGoal`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Returns the map entity a bot must activate to move an entity out of its way, and the goal for it
    /// (`BotGetActivateGoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - entity: The game entity in the way, such as a door.
    /// - Returns: The map entity (by its number in the map's entity list) and the goal; `nil` when there is
    ///   nothing to activate.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func activateGoal(_ client: Int, entity: Int) throws(EngineError) -> (
        mapEntity: Int32, goal: BotActivateGoal
    )? {
        let found = try searchActivateGoal(client, entity: entity)
        return found.mapEntity == 0 ? nil : found
    }

    /// Looks for the map entity that moves `entity` out of a bot's way, as `BotGetActivateGoal` does.
    ///
    /// Unlike ``activateGoal(_:entity:)``, a failed search still gives the goal it left, because the search may
    /// have switched routing areas off that the caller must switch on again.
    ///
    /// A door that opens when shot is its own goal. Otherwise the search follows the door's `targetname` to the
    /// `func_button` or `trigger_multiple` that targets it, through up to nine `target_relay` or `target_delay`
    /// entities, going back a step when a branch runs out.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - entity: The game entity in the way.
    /// - Returns: The map entity to activate, 0 for none, and the goal as the search left it.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func searchActivateGoal(_ client: Int, entity: Int) throws(EngineError) -> (
        mapEntity: Int32, goal: BotActivateGoal
    ) {
        var goal = BotActivateGoal()
        let information = try botEntityInformation(entity)
        let model = "*\(information.modelIndex)"
        var mapEntity = try nextMapEntity(after: 0)
        while mapEntity != 0 {
            if let value = try mapEntityValue(mapEntity, key: "model", capacity: 128), value == model { break }
            mapEntity = try nextMapEntity(after: mapEntity)
        }
        guard mapEntity != 0 else {
            try botPrint(.error, "BotGetActivateGoal: no entity found with model %s\n", .string(model))
            return (0, goal)
        }
        let className = try mapEntityValue(mapEntity, key: "classname", capacity: 128) ?? ""
        if className == "func_door" {
            // A door with health opens when shot.
            if let health = try mapEntityFloat(mapEntity, key: "health"), health != 0 {
                _ = try fillDoorActivateGoal(client, mapEntity: mapEntity, into: &goal)
                return (mapEntity, goal)
            }
            // A door that starts open closes by itself.
            if (try mapEntityInteger(mapEntity, key: "spawnflags") ?? 0) & 1 != 0 { return (0, goal) }
            // The door is open or opening already.
            let origin = try mapEntityVector(mapEntity, key: "origin") ?? .zero
            if origin != information.origin { return (0, goal) }
            try storeDoorAreas(of: mapEntity, in: &goal)
        }
        // The bot is blocked by, or standing on, a button.
        if className == "func_button" { return (0, goal) }
        guard let targetName = try mapEntityValue(mapEntity, key: "targetname", capacity: 128) else {
            if bots.variables.developer.integer != 0 {
                try botPrint(.error, "BotGetActivateGoal: entity with model \"%s\" has no targetname\n", .string(model))
            }
            return (0, goal)
        }
        let activator = try searchActivator(client, targetName: targetName, goal: &goal)
        return (activator, goal)
    }

    /// Stores the mover areas a door is in, those with reachabilities first, as `BotGetActivateGoal` does.
    ///
    /// - Parameters:
    ///   - mapEntity: The door, by its number in the map's entity list.
    ///   - goal: The goal whose areas fill, to at most ``BotActivateGoal/areaCapacity``.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func storeDoorAreas(of mapEntity: Int32, in goal: inout BotActivateGoal) throws(EngineError) {
        guard let model = try mapModelIndex(mapEntity, capacity: Self.infoStringCapacity) else { return }
        let bounds = try modelBounds(model: model, entityType: EntityType.mover.rawValue, contents: 0)
        let areas = try boxAreas(
            minimums: bounds.mins, maximums: bounds.maxs, capacity: BotActivateGoal.areaCapacity * 2)
        for wantsReachability in [true, false] {
            for area in areas {
                if goal.areas.count >= BotActivateGoal.areaCapacity { break }
                if (try areaReachability(area) != 0) != wantsReachability { continue }
                if try areaInformation(area)?.contents.contains(.mover) == true { goal.areas.append(area) }
            }
        }
    }

    /// Returns the button or trigger that opens a door, following the targets from its `targetname`.
    ///
    /// This is the loop of `BotGetActivateGoal`.
    ///
    /// id keeps ten names and ten search positions; a relay found at the tenth level writes one past both, which
    /// the port keeps room for, and the search ends there.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - targetName: The door's `targetname`.
    ///   - goal: The goal the search fills.
    /// - Returns: The button or trigger, by its number in the map's entity list, or 0 for none.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func searchActivator(
        _ client: Int, targetName: String, goal: inout BotActivateGoal
    ) throws(EngineError) -> Int32 {
        var names = [String](repeating: "", count: 11)
        names[0] = targetName
        var positions = [Int32](repeating: 0, count: 11)
        positions[0] = try nextMapEntity(after: 0)
        var level = 0
        while level >= 0 && level < 10 {
            var mapEntity = positions[level]
            while mapEntity != 0 {
                if let target = try mapEntityValue(mapEntity, key: "target", capacity: 128), target == names[level] {
                    positions[level] = try nextMapEntity(after: mapEntity)
                    break
                }
                mapEntity = try nextMapEntity(after: mapEntity)
            }
            guard mapEntity != 0 else {
                if bots.variables.developer.integer != 0 {
                    try botPrint(.error, "BotGetActivateGoal: no entity with target \"%s\"\n", .string(names[level]))
                }
                level -= 1
                continue
            }
            guard let className = try mapEntityValue(mapEntity, key: "classname", capacity: 128) else {
                if bots.variables.developer.integer != 0 {
                    try botPrint(
                        .error, "BotGetActivateGoal: entity with target \"%s\" has no classname\n",
                        .string(names[level]))
                }
                continue
            }
            switch className {
            case "func_button":
                if !(try fillButtonActivateGoal(client, mapEntity: mapEntity, into: &goal)) { continue }
                if try isActivatorUsable(client, goal: &goal) { return mapEntity }
            case "trigger_multiple":
                if !(try fillTriggerActivateGoal(client, mapEntity: mapEntity, into: &goal)) { continue }
                if try isActivatorUsable(client, goal: &goal) { return mapEntity }
            case "target_relay", "target_delay":
                // The button or trigger may be linked through a relay or a delay.
                if let name = try mapEntityValue(mapEntity, key: "targetname", capacity: 128) {
                    names[level + 1] = name
                    level += 1
                    positions[level] = try nextMapEntity(after: 0)
                }
            default:
                // A `func_timer` or anything else is skipped.
                continue
            }
        }
        return 0
    }

    /// Returns `true` if a bot can go for a button or trigger goal, giving the goal its time limit; otherwise,
    /// `false`.
    ///
    /// A goal the bot has tried for more than two seconds, still on top of its stack, is not usable again. In an
    /// area with reachabilities the blocking entity's areas are switched off, and the goal is usable only when
    /// a route reaches it; it then gets the travel time plus five seconds.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - goal: The goal; its areas may be switched off and its time set.
    /// - Returns: `true` if the bot can go for it; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func isActivatorUsable(_ client: Int, goal: inout BotActivateGoal) throws(EngineError) -> Bool {
        let now = bots.floatTime
        // The bot tries to activate this one already.
        if let top = bots.states[client].topActivateGoal, top.isInUse, top.goal.entity == goal.goal.entity,
            top.time > now, top.startTime < now - 2
        {
            return false
        }
        let state = bots.states[client]
        if try areaReachability(state.area) != 0 {
            try enableActivateGoalAreas(&goal, enable: false)
            let time = try areaTravelTime(
                from: state.area, origin: state.origin, to: goal.goal.area, travelFlags: state.travelFlags)
            // The button or trigger is not reachable.
            if time == 0 { return false }
            goal.time = now + Float(time) * 0.01 + 5
        }
        return true
    }
}
