// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`BotResetAvoidGoals`, `BotAddToAvoidGoals`, `BotRemoveFromAvoidGoals`,
// `BotAvoidGoalTime`, `BotSetAvoidGoalTime`, `BotPushGoal`, `BotPopGoal`, `BotEmptyGoalStack`, `BotGetTopGoal`,
// `BotGetSecondGoal`, `BotDumpGoalStack`, `BotDumpAvoidGoals`, `BotSaveGoalFuzzyLogic`)

import Quake3Foundation

extension BotLibrary {
    /// Clears every avoided goal of a state (`BotResetAvoidGoals`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func resetAvoidGoals(_ handle: Int32, world: some BotLibraryImport) {
        guard goals.state(handle, print: world.print) != nil else { return }
        goals.states[Int(handle)]?.avoidGoals = Array(repeating: 0, count: BotGoalSystem.maximumAvoidGoals)
        goals.states[Int(handle)]?.avoidGoalTimes = Array(repeating: 0, count: BotGoalSystem.maximumAvoidGoals)
    }

    /// Avoids a goal for a while, renewing it if it is avoided already (`BotAddToAvoidGoals`).
    ///
    /// When every slot is taken by a goal still avoided, nothing changes.
    ///
    /// - Parameters:
    ///   - handle: The state's handle, already checked.
    ///   - number: The goal's number.
    ///   - time: The seconds to avoid it.
    mutating func addToAvoidGoals(_ handle: Int32, number: Int32, time: Float) {
        guard var state = goals.states[Int(handle)] else { return }
        let now = navigation.time
        if let slot = state.avoidGoals.firstIndex(of: number) ?? state.avoidGoalTimes.firstIndex(where: { $0 < now }) {
            state.avoidGoals[slot] = number
            state.avoidGoalTimes[slot] = now + time
        }
        goals.states[Int(handle)] = state
    }

    /// Stops avoiding a goal (`BotRemoveFromAvoidGoals`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - number: The goal's number.
    ///   - world: The world, for messages.
    public mutating func removeFromAvoidGoals(_ handle: Int32, number: Int32, world: some BotLibraryImport) {
        guard let state = goals.state(handle, print: world.print) else { return }
        let now = navigation.time
        if let slot = state.avoidGoals.indices.first(where: {
            state.avoidGoals[$0] == number && state.avoidGoalTimes[$0] >= now
        }) {
            goals.states[Int(handle)]?.avoidGoalTimes[slot] = 0
        }
    }

    /// Returns the seconds a goal is still avoided (`BotAvoidGoalTime`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - number: The goal's number.
    ///   - world: The world, for messages.
    /// - Returns: The seconds left, or 0 when the goal isn't avoided.
    public func avoidGoalTime(_ handle: Int32, number: Int32, world: some BotLibraryImport) -> Float {
        guard let state = goals.state(handle, print: world.print) else { return 0 }
        let now = navigation.time
        for slot in state.avoidGoals.indices where state.avoidGoals[slot] == number && state.avoidGoalTimes[slot] >= now
        {
            return state.avoidGoalTimes[slot] - now
        }
        return 0
    }

    /// Avoids a goal for some seconds, or for its item's respawn time when `time` is negative
    /// (`BotSetAvoidGoalTime`).
    ///
    /// A negative time looks the goal up among the level's items and avoids it for the item's respawn time: 30
    /// seconds when it has none, at least 10; a goal that is no level item is then left alone.
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - number: The goal's number.
    ///   - time: The seconds, or a negative number for the respawn time.
    ///   - world: The world, for messages.
    public mutating func setAvoidGoalTime(_ handle: Int32, number: Int32, time: Float, world: some BotLibraryImport) {
        guard goals.state(handle, print: world.print) != nil else { return }
        guard time < 0 else { return addToAvoidGoals(handle, number: number, time: time) }
        guard let items = goals.items, let item = goals.levelItems.first(where: { $0.number == number }) else {
            return
        }
        addToAvoidGoals(handle, number: number, time: Self.avoidTime(respawn: items.items[Int(item.itemInfo)]))
    }

    /// Returns the seconds a bot avoids an item it took: the respawn time, 30 when there is none, at least 10
    /// (`AVOID_DEFAULT_TIME`, `AVOID_MINIMUM_TIME`).
    ///
    /// - Parameter item: The item's description.
    /// - Returns: The seconds.
    static func avoidTime(respawn item: ItemInformation) -> Float {
        var time = item.respawnTime
        if time == 0 { time = 30 }
        return time < 10 ? 10 : time
    }

    /// Pushes a goal on a state's stack (`BotPushGoal`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - goal: The goal.
    ///   - world: The world, for messages.
    public mutating func pushGoal(_ handle: Int32, _ goal: BotGoal, world: some BotLibraryImport) {
        guard let state = goals.state(handle, print: world.print) else { return }
        guard state.top < BotGoalSystem.maximumGoalStack - 1 else {
            world.print(.error, "goal heap overflow\n")
            return
        }
        goals.states[Int(handle)]?.top += 1
        goals.states[Int(handle)]?.stack[state.top + 1] = goal
    }

    /// Pops the top goal of a state's stack, if any (`BotPopGoal`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func popGoal(_ handle: Int32, world: some BotLibraryImport) {
        guard let state = goals.state(handle, print: world.print), state.top > 0 else { return }
        goals.states[Int(handle)]?.top -= 1
    }

    /// Empties a state's stack (`BotEmptyGoalStack`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func emptyGoalStack(_ handle: Int32, world: some BotLibraryImport) {
        guard goals.state(handle, print: world.print) != nil else { return }
        goals.states[Int(handle)]?.top = 0
    }

    /// Returns the top goal of a state's stack (`BotGetTopGoal`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    /// - Returns: The goal, or `nil` when the stack is empty.
    public func topGoal(_ handle: Int32, world: some BotLibraryImport) -> BotGoal? {
        guard let state = goals.state(handle, print: world.print), state.top > 0 else { return nil }
        return state.stack[state.top]
    }

    /// Returns the goal below the top of a state's stack (`BotGetSecondGoal`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    /// - Returns: The goal, or `nil` when the stack holds fewer than two.
    public func secondGoal(_ handle: Int32, world: some BotLibraryImport) -> BotGoal? {
        guard let state = goals.state(handle, print: world.print), state.top > 1 else { return nil }
        return state.stack[state.top - 1]
    }

    /// Checks a state for id's goal-stack and avoid-goal dumps, which wrote only to the library's log
    /// (`BotDumpGoalStack`, `BotDumpAvoidGoals`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public func dumpGoals(_ handle: Int32, world: some BotLibraryImport) {
        _ = goals.state(handle, print: world.print)
    }

    /// Checks a state for id's `BotSaveGoalFuzzyLogic`, whose body was commented out.
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public func saveGoalFuzzyLogic(_ handle: Int32, world: some BotLibraryImport) {
        _ = goals.state(handle, print: world.print)
    }
}
