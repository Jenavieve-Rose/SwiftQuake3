// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the goal AI's `trap_Bot*` calls for level items, camp spots and choosing goals)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Chooses a bot's long-term item goal and pushes it on the goal stack, and returns whether there was one
    /// (`trap_BotChooseLTGItem`).
    ///
    /// - Parameters:
    ///   - goalState: The bot's goal state.
    ///   - origin: The bot's origin.
    ///   - inventory: The bot's inventory.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    /// - Returns: `true` if a goal was chosen; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func chooseBotLongTermGoalItem(
        _ goalState: BotGoalStateHandle?, origin: Vector3, inventory: [Int32], travelFlags: Int32
    ) throws(EngineError) -> Bool {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.chooseLongTermGoal(
                goalState?.rawValue ?? 0, origin: origin, inventory: inventory,
                travelFlags: AASRouteFlags(rawValue: travelFlags),
                world: world)
        }
    }

    /// Chooses a nearby item goal on the way and pushes it on the goal stack, and returns whether there was one
    /// (`trap_BotChooseNBGItem`).
    ///
    /// - Parameters:
    ///   - goalState: The bot's goal state.
    ///   - origin: The bot's origin.
    ///   - inventory: The bot's inventory.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    ///   - longTermGoal: The long-term goal the nearby goal must not take the bot too far from, or `nil`.
    ///   - maximumTime: The longest travel time to the item, in seconds.
    /// - Returns: `true` if a goal was chosen; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func chooseBotNearbyGoalItem(
        _ goalState: BotGoalStateHandle?, origin: Vector3, inventory: [Int32], travelFlags: Int32,
        longTermGoal: BotGoal?, maximumTime: Float
    ) throws(EngineError) -> Bool {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.chooseNearbyGoal(
                goalState?.rawValue ?? 0, origin: origin, inventory: inventory,
                travelFlags: AASRouteFlags(rawValue: travelFlags),
                longTermGoal: longTermGoal, maximumTime: maximumTime, world: world)
        }
    }

    /// Returns `true` if a point touches a goal's box; otherwise, `false` (`trap_BotTouchingGoal`).
    ///
    /// - Parameters:
    ///   - origin: The point.
    ///   - goal: The goal.
    /// - Returns: `true` if the point touches the goal; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func isBotTouchingGoal(_ origin: Vector3, _ goal: BotGoal) throws(EngineError) -> Bool {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.isTouchingGoal(origin, goal, world: world)
        }
    }

    /// Returns `true` if an item goal is in the viewer's potentially visible set but its item can't be seen;
    /// otherwise, `false` (`trap_BotItemGoalInVisButNotVisible`).
    ///
    /// - Parameters:
    ///   - viewer: The viewer's entity.
    ///   - eye: The viewer's eyes.
    ///   - viewAngles: The viewer's view angles.
    ///   - goal: The item goal.
    /// - Returns: `true` if the item should be there but isn't seen; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func isBotItemGoalHidden(viewer: Int, eye: Vector3, viewAngles: Vector3, goal: BotGoal)
        throws(EngineError) -> Bool
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.isItemGoalHidden(Int32(viewer), eye: eye, goal: goal, world: world)
        }
    }

    /// Returns the next level item of a class after an index, and its index (`trap_BotGetLevelItemGoal`).
    ///
    /// - Parameters:
    ///   - index: The index to search after, -1 for the first.
    ///   - classname: The item's class name, such as `team_CTF_redflag`.
    /// - Returns: The item's index and goal, or `nil` when there is none after `index`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func levelItemGoal(after index: Int32, classname: String) throws(EngineError)
        -> (index: Int32, goal: BotGoal)?
    {
        var goal = BotGoal()
        let found = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.levelItemGoal(after: index, named: classname, into: &goal)
        }
        return found == -1 ? nil : (found, goal)
    }

    /// Returns the next camp spot after a number, and its number (`trap_BotGetNextCampSpotGoal`).
    ///
    /// - Parameter number: The number to search after, 0 for the first.
    /// - Returns: The camp spot's number and goal, or `nil` after the last.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func nextCampSpotGoal(after number: Int32) throws(EngineError) -> (number: Int32, goal: BotGoal)? {
        var goal = BotGoal()
        let found = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.nextCampSpotGoal(after: number, into: &goal)
        }
        return found == 0 ? nil : (found, goal)
    }

    /// Returns the goal of a named map location (`trap_BotGetMapLocationGoal`).
    ///
    /// - Parameter name: The location's name.
    /// - Returns: The goal, or `nil` when the map has no such location.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func mapLocationGoal(_ name: String) throws(EngineError) -> BotGoal? {
        var goal = BotGoal()
        let found = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.mapLocationGoal(named: name, into: &goal)
        }
        return found ? goal : nil
    }

    /// Brings the goal AI's level items up to date with the entities (`trap_BotUpdateEntityItems`).
    ///
    /// - Throws: `EngineError` when the library is already in use.
    mutating func updateBotEntityItems() throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.updateEntityItems(world: world)
        }
    }
}
