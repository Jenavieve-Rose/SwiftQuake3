// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotSetMovedir`, `BotModelMinsMaxs`, `BotFuncButtonActivateGoal`,
// `BotFuncDoorActivateGoal`, `BotTriggerMultipleActivateGoal`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Returns the direction a mover with the map's `angle` key moves in (`BotSetMovedir`).
    ///
    /// The map's angles `(0, -1, 0)` and `(0, -2, 0)` mean straight up and straight down; any other angles give
    /// their forward direction.
    ///
    /// ```swift
    /// try NativeGame.moveDirection(forAngles: Vector3(0, -1, 0))  // (0, 0, 1)
    /// ```
    ///
    /// - Parameter angles: The mover's angles, in degrees.
    /// - Returns: The unit direction.
    /// - Throws: Nothing at present; the signature matches the other activate calls.
    static func moveDirection(forAngles angles: Vector3) throws(EngineError) -> Vector3 {
        if angles == Vector3(0, -1, 0) { return Vector3(0, 0, 1) }
        if angles == Vector3(0, -2, 0) { return Vector3(0, 0, -1) }
        return GameMath.directions(of: angles).forward
    }

    /// Returns the first entity in use with a map model, and its box in the world (`BotModelMinsMaxs`).
    ///
    /// - Parameters:
    ///   - model: The model's index (`*n` in the map).
    ///   - entityType: The `ET_*` type the entity must have, or 0 for any.
    ///   - contents: The contents the entity must have exactly, or 0 for any.
    /// - Returns: The entity's number and its box's corners; 0 and zero corners when no entity has the model.
    /// - Throws: Nothing at present; the signature matches the other activate calls.
    func modelBounds(model: Int32, entityType: Int32, contents: Int32) throws(EngineError) -> (
        entity: Int32, mins: Vector3, maxs: Vector3
    ) {
        for number in 0..<level.entityCount {
            let entity = entities[number]
            if !entity.isInUse { continue }
            if entityType != 0 && entity.state.entityType != entityType { continue }
            if contents != 0 && entity.shared.contents != contents { continue }
            if entity.state.modelIndex == model {
                let origin = entity.shared.origin
                return (Int32(number), origin + entity.shared.minimums, origin + entity.shared.maximums)
            }
        }
        return (0, .zero, .zero)
    }

    /// Returns the goal for pressing or shooting a map's `func_button`, or `nil` when no area reaches it
    /// (`BotFuncButtonActivateGoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - mapEntity: The button, by its number in the map's entity list.
    /// - Returns: The goal: a spot in front of the button, or the bot's own spot for a button it can shoot.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func buttonActivateGoal(_ client: Int, mapEntity: Int32) throws(EngineError) -> BotActivateGoal? {
        var goal = BotActivateGoal()
        return try fillButtonActivateGoal(client, mapEntity: mapEntity, into: &goal) ? goal : nil
    }

    /// Returns the goal for shooting a map's `func_door` that opens when shot (`BotFuncDoorActivateGoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - mapEntity: The door, by its number in the map's entity list.
    /// - Returns: The goal at the bot's own spot, aiming at the door's middle; `nil` when the door has no model.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func doorActivateGoal(_ client: Int, mapEntity: Int32) throws(EngineError) -> BotActivateGoal? {
        var goal = BotActivateGoal()
        return try fillDoorActivateGoal(client, mapEntity: mapEntity, into: &goal) ? goal : nil
    }

    /// Returns the goal for walking into a map's `trigger_multiple`, or `nil` when no area reaches it
    /// (`BotTriggerMultipleActivateGoal`).
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - mapEntity: The trigger, by its number in the map's entity list.
    /// - Returns: The goal: the trigger's box.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func triggerMultipleActivateGoal(_ client: Int, mapEntity: Int32) throws(EngineError) -> BotActivateGoal? {
        var goal = BotActivateGoal()
        return try fillTriggerActivateGoal(client, mapEntity: mapEntity, into: &goal) ? goal : nil
    }

    /// Returns the model index of a map entity's `model` key (`*n`), or `nil` for none or 0.
    ///
    /// - Parameters:
    ///   - mapEntity: The entity, by its number in the map's entity list.
    ///   - capacity: The size of id's buffer for the key's value.
    /// - Returns: The index, read as `atoi` reads the text after the first character.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func mapModelIndex(_ mapEntity: Int32, capacity: Int) throws(EngineError) -> Int32? {
        let model = try mapEntityValue(mapEntity, key: "model", capacity: capacity) ?? ""
        guard !model.isEmpty else { return nil }
        let index = QVMLibrary.integer(from: String(gameBytes: model.gameBytes.dropFirst()))
        return index == 0 ? nil : index
    }

    /// Fills `goal` for a button, as `BotFuncButtonActivateGoal` fills id's structure; returns whether it found one.
    ///
    /// Only the fields id writes change, in its order, so that a later button sees what an earlier one left.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - mapEntity: The button, by its number in the map's entity list.
    ///   - goal: The goal to fill; its areas and times stay.
    /// - Returns: `true` if a goal was made; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func fillButtonActivateGoal(
        _ client: Int, mapEntity: Int32, into goal: inout BotActivateGoal
    ) throws(EngineError) -> Bool {
        goal.shoot = false
        goal.target = .zero
        guard let model = try mapModelIndex(mapEntity, capacity: 128) else { return false }
        let bounds = try modelBounds(model: model, entityType: EntityType.mover.rawValue, contents: 0)
        _ = try mapEntityFloat(mapEntity, key: "lip")
        let angle = try mapEntityFloat(mapEntity, key: "angle") ?? 0
        let direction = try Self.moveDirection(forAngles: Vector3(0, angle, 0))
        let size = bounds.maxs - bounds.mins
        let origin = (bounds.mins + bounds.maxs) * 0.5
        var distance = abs(direction.x) * size.x + abs(direction.y) * size.y + abs(direction.z) * size.z
        distance *= 0.5
        let health = try mapEntityFloat(mapEntity, key: "health") ?? 0
        let state = bots.states[client]
        if health != 0 {
            let shootAt = origin + direction * -distance
            goal.target = shootAt
            goal.shoot = true
            let trace = try botTrace(
                from: state.eye, minimums: .zero, maximums: .zero, to: shootAt, passing: state.entity,
                mask: Self.shotMask)
            // The button is visible from where the bot stands.
            if trace.fraction >= 1 || trace.entity == bounds.entity {
                goal.goal.entity = bounds.entity
                goal.goal.number = 0
                goal.goal.flags = []
                goal.goal.origin = state.origin
                goal.goal.area = state.area
                goal.goal.mins = Vector3(-8, -8, -8)
                goal.goal.maxs = Vector3(8, 8, 8)
                return true
            }
            // Find a spot the button is visible from, and shoot it from there.
            distance = try crouchedDistance(distance, along: direction)
            let start = origin + direction * -distance + Vector3(0, 0, 24)
            let found = try traceAreas(from: start, to: start - Vector3(0, 0, 512), capacity: 10)
            var index = found.areas.count - 1
            while index >= 0 {
                if try areaReachability(found.areas[index]) != 0 { break }
                index -= 1
            }
            guard index >= 0 else { return false }
            goal.goal.origin = found.points[index]
            goal.goal.area = found.areas[index]
            goal.goal.mins = Vector3(8, 8, 8)
            goal.goal.maxs = Vector3(-8, -8, -8)
            Self.widen(&goal.goal, along: direction)
            goal.goal.entity = bounds.entity
            goal.goal.number = 0
            goal.goal.flags = []
            return true
        }
        distance = try crouchedDistance(distance, along: direction)
        let start = origin + direction * -distance + Vector3(0, 0, 24)
        let areas = try traceAreas(from: start, to: start - Vector3(0, 0, 100), capacity: 10).areas
        for area in areas where try areaReachability(area) != 0 {
            goal.goal.origin = origin
            goal.goal.area = area
            goal.goal.mins = bounds.mins - origin
            goal.goal.maxs = bounds.maxs - origin
            Self.widen(&goal.goal, along: direction)
            goal.goal.entity = bounds.entity
            goal.goal.number = 0
            goal.goal.flags = []
            return true
        }
        return false
    }

    /// Returns `distance` lengthened by a crouching player's box along `direction`, as the button code does.
    ///
    /// - Parameters:
    ///   - distance: The touch distance of the button.
    ///   - direction: The button's move direction.
    /// - Returns: The distance plus, on each axis, the box's extent away from the button.
    /// - Throws: `EngineError` when the bot library fails.
    private mutating func crouchedDistance(_ distance: Float, along direction: Vector3) throws(EngineError) -> Float {
        let box = try presenceBoundingBox(Self.crouchPresence)
        var distance = distance
        for axis in 0..<3 {
            let extent = direction[axis] < 0 ? box.maxs[axis] : box.mins[axis]
            distance += abs(direction[axis]) * abs(extent)
        }
        return distance
    }

    /// Grows a button goal's box by one unit on the side the button faces, as id's `extramins`/`extramaxs` do.
    ///
    /// - Parameters:
    ///   - goal: The goal whose box grows.
    ///   - direction: The button's move direction.
    private static func widen(_ goal: inout BotGoal, along direction: Vector3) {
        for axis in 0..<3 {
            if direction[axis] < 0 {
                goal.maxs[axis] += abs(direction[axis]) * 1
            } else {
                goal.mins[axis] += abs(direction[axis]) * 1
            }
        }
    }

    /// Fills `goal` for a door to shoot, as `BotFuncDoorActivateGoal` does; returns whether the door has a model.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - mapEntity: The door, by its number in the map's entity list.
    ///   - goal: The goal to fill; its areas and times stay.
    /// - Returns: `true` if a goal was made; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func fillDoorActivateGoal(
        _ client: Int, mapEntity: Int32, into goal: inout BotActivateGoal
    ) throws(EngineError) -> Bool {
        guard let model = try mapModelIndex(mapEntity, capacity: Self.infoStringCapacity) else { return false }
        let bounds = try modelBounds(model: model, entityType: EntityType.mover.rawValue, contents: 0)
        goal.target = (bounds.mins + bounds.maxs) * 0.5
        goal.shoot = true
        let state = bots.states[client]
        goal.goal.entity = bounds.entity
        goal.goal.number = 0
        goal.goal.flags = []
        goal.goal.origin = state.origin
        goal.goal.area = state.area
        goal.goal.mins = Vector3(-8, -8, -8)
        goal.goal.maxs = Vector3(8, 8, 8)
        return true
    }

    /// Fills `goal` for a trigger, as `BotTriggerMultipleActivateGoal` does; returns whether an area reaches it.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - mapEntity: The trigger, by its number in the map's entity list.
    ///   - goal: The goal to fill; its areas and times stay.
    /// - Returns: `true` if a goal was made; otherwise, `false`.
    /// - Throws: `EngineError` when the bot library fails.
    mutating func fillTriggerActivateGoal(
        _ client: Int, mapEntity: Int32, into goal: inout BotActivateGoal
    ) throws(EngineError) -> Bool {
        goal.shoot = false
        goal.target = .zero
        guard let model = try mapModelIndex(mapEntity, capacity: 128) else { return false }
        let trigger = Int32(bitPattern: ContentFlags.trigger.rawValue)
        let bounds = try modelBounds(model: model, entityType: 0, contents: trigger)
        let origin = (bounds.mins + bounds.maxs) * 0.5
        let start = origin + Vector3(0, 0, 24)
        let areas = try traceAreas(from: start, to: start - Vector3(0, 0, 100), capacity: 10).areas
        for area in areas where try areaReachability(area) != 0 {
            goal.goal.origin = origin
            goal.goal.area = area
            goal.goal.mins = bounds.mins - origin
            goal.goal.maxs = bounds.maxs - origin
            goal.goal.entity = bounds.entity
            goal.goal.number = 0
            goal.goal.flags = []
            return true
        }
        return false
    }

    /// The contents a shot stops at, as the library's trace takes them (`MASK_SHOT`).
    static let shotMask = Int32(bitPattern: ContentFlags.shot.rawValue)

    /// The presence of a crouching player (`PRESENCE_CROUCH`).
    static let crouchPresence: Int32 = 4

    /// The size of id's info-string buffers, terminating zero included (`MAX_INFO_STRING`).
    static let infoStringCapacity = 1024
}
