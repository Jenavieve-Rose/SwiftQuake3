// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the goal AI's `trap_Bot*` calls for goal states, stacks and avoid goals)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Gives a bot a state in the goal AI (`trap_BotAllocGoalState`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The goal state, or `nil` when the library has none free.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func allocateBotGoalState(client: Int) throws(EngineError) -> BotGoalStateHandle? {
        let handle = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.allocateGoalState(client: Int32(client))
        }
        return BotGoalStateHandle(rawValue: handle)
    }

    /// Frees a goal state (`trap_BotFreeGoalState`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func freeBotGoalState(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.freeGoalState(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Clears a goal state's stack and avoid goals, keeping its item weights (`trap_BotResetGoalState`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotGoalState(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.resetGoalState(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Loads a goal state's item weights, and returns the library's status (`trap_BotLoadItemWeights`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - file: The item weight file.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func loadBotItemWeights(_ goalState: BotGoalStateHandle?, file: String) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.loadItemWeights(goalState?.rawValue ?? 0, file: file, world: world).rawValue
        }
    }

    /// Clears a goal state's avoid goals (`trap_BotResetAvoidGoals`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotAvoidGoals(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.resetAvoidGoals(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Removes a goal from a goal state's avoid goals (`trap_BotRemoveFromAvoidGoals`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - number: The goal's number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func removeFromBotAvoidGoals(_ goalState: BotGoalStateHandle?, number: Int32) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.removeFromAvoidGoals(goalState?.rawValue ?? 0, number: number, world: world)
        }
    }

    /// Returns how long a goal is still avoided, in seconds (`trap_BotAvoidGoalTime`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - number: The goal's number.
    /// - Returns: The time left, 0 for a goal not avoided.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botAvoidGoalTime(_ goalState: BotGoalStateHandle?, number: Int32) throws(EngineError) -> Float {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.avoidGoalTime(goalState?.rawValue ?? 0, number: number, world: world)
        }
    }

    /// Avoids a goal for a time (`trap_BotSetAvoidGoalTime`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - number: The goal's number.
    ///   - time: The seconds to avoid it.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func setBotAvoidGoalTime(_ goalState: BotGoalStateHandle?, number: Int32, time: Float)
        throws(EngineError)
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.setAvoidGoalTime(goalState?.rawValue ?? 0, number: number, time: time, world: world)
        }
    }

    /// Prints a goal state's avoid goals (`trap_BotDumpAvoidGoals`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func dumpBotAvoidGoals(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.dumpGoals(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Pushes a goal on a goal state's stack (`trap_BotPushGoal`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - goal: The goal.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func pushBotGoal(_ goalState: BotGoalStateHandle?, _ goal: BotGoal) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.pushGoal(goalState?.rawValue ?? 0, goal, world: world)
        }
    }

    /// Pops the top goal off a goal state's stack (`trap_BotPopGoal`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func popBotGoal(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.popGoal(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Empties a goal state's stack (`trap_BotEmptyGoalStack`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func emptyBotGoalStack(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.emptyGoalStack(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Prints a goal state's stack (`trap_BotDumpGoalStack`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func dumpBotGoalStack(_ goalState: BotGoalStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.dumpGoals(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Returns the goal on top of a goal state's stack (`trap_BotGetTopGoal`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Returns: The goal, or `nil` for an empty stack.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func topBotGoal(_ goalState: BotGoalStateHandle?) throws(EngineError) -> BotGoal? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.topGoal(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Returns the goal under the top of a goal state's stack (`trap_BotGetSecondGoal`).
    ///
    /// - Parameter goalState: The goal state.
    /// - Returns: The goal, or `nil` when the stack has fewer than two.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func secondBotGoal(_ goalState: BotGoalStateHandle?) throws(EngineError) -> BotGoal? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.secondGoal(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Returns the name of a level item or map location, cut to a buffer (`trap_BotGoalName`).
    ///
    /// - Parameters:
    ///   - number: The goal's number.
    ///   - capacity: The size of id's buffer, with its zero byte.
    /// - Returns: The name, empty for a number that names nothing.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botGoalName(_ number: Int32, capacity: Int) throws(EngineError) -> String {
        let name = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.goalName(number)
        }
        return String(gameBytes: (name ?? "").gameBytes.prefix(max(capacity - 1, 0)))
    }

    /// Writes a goal state's item weights to a file (`trap_BotSaveGoalFuzzyLogic`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - file: The file.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func saveBotGoalFuzzyLogic(_ goalState: BotGoalStateHandle?, file: String) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.saveGoalFuzzyLogic(goalState?.rawValue ?? 0, world: world)
        }
    }

    /// Makes a child's item weights from two parents' (`trap_BotInterbreedGoalFuzzyLogic`).
    ///
    /// - Parameters:
    ///   - firstParent: The first parent's goal state.
    ///   - secondParent: The second parent's goal state.
    ///   - child: The child's goal state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func interbreedBotGoalFuzzyLogic(
        _ firstParent: BotGoalStateHandle?, _ secondParent: BotGoalStateHandle?, child: BotGoalStateHandle?
    ) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.interbreedGoalFuzzyLogic(
                firstParent?.rawValue ?? 0, secondParent?.rawValue ?? 0, child: child?.rawValue ?? 0, world: world)
        }
    }

    /// Changes a goal state's item weights at random within a range (`trap_BotMutateGoalFuzzyLogic`).
    ///
    /// - Parameters:
    ///   - goalState: The goal state.
    ///   - range: How far each weight may move.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func mutateBotGoalFuzzyLogic(_ goalState: BotGoalStateHandle?, range: Float) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.mutateGoalFuzzyLogic(goalState?.rawValue ?? 0, world: world)
        }
    }
}
