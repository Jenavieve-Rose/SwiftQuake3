// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_AI_*` goal cases)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

extension GameBridge {
    /// The number of entries in an inventory the game passes (`MAX_ITEMS`).
    static let inventoryCount = 256

    /// Answers one of the goal AI's calls (`be_ai_goal.c` through `SV_GameSystemCalls`).
    ///
    /// Structures are copied out of the module's memory before the call and, for a call that fills one, back
    /// whole after it. A call that writes only some of a goal's fields reads the goal first, so the rest stay.
    ///
    /// - Parameters:
    ///   - call: The call: one of the goal cases.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result, 0 for one that has none.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    func performGoalCall(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .initialiseLevelItems, .updateEntityItems:
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                if call == .initialiseLevelItems {
                    library.initializeLevelItems(world: world)
                } else {
                    library.updateEntityItems(world: world)
                }
                return 0
            }
        case .goalName:
            return try writeGoalName(words, in: &machine)
        case .isTouchingGoal:
            let origin = try words.vector(1, in: machine.memory)
            let goal = try Self.goal(at: words.address(2, in: machine.memory), in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.isTouchingGoal(origin, goal, world: world) ? 1 : 0
            }
        case .isItemGoalHidden:
            let viewer = try words.integer(1, in: machine.memory)
            let eye = try words.vector(2, in: machine.memory)
            _ = try words.address(3, in: machine.memory)
            let goal = try Self.goal(at: words.address(4, in: machine.memory), in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.isItemGoalHidden(viewer, eye: eye, goal: goal, world: world) ? 1 : 0
            }
        case .levelItemGoal, .nextCampSpotGoal, .mapLocationGoal:
            return try performGoalLookup(call, words, in: &machine)
        case .allocateGoalState:
            let client = try words.integer(1, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, _ throws(EngineError) in
                library.allocateGoalState(client: client)
            }
        case .interbreedGoalFuzzyLogic:
            let (first, second) = (try words.integer(1, in: machine.memory), try words.integer(2, in: machine.memory))
            let child = try words.integer(3, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.interbreedGoalFuzzyLogic(first, second, child: child, world: world)
                return 0
            }
        case .chooseLongTermGoal, .chooseNearbyGoal:
            return try chooseGoal(call, words, in: &machine)
        default:
            return try performGoalStateCall(call, try words.integer(1, in: machine.memory), words, in: &machine)
        }
    }

    /// Answers a goal call whose first argument is a goal state.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - handle: The goal state.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result, 0 for one that has none.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func performGoalStateCall(
        _ call: BotIntelligenceCall, _ handle: Int32, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .pushGoal:
            let goal = try Self.goal(at: words.address(2, in: machine.memory), in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.pushGoal(handle, goal, world: world)
                return 0
            }
        case .topGoal, .secondGoal:
            let address = try words.address(2, in: machine.memory)
            let goal = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                call == .topGoal ? library.topGoal(handle, world: world) : library.secondGoal(handle, world: world)
            }
            guard let goal else { return 0 }
            try Self.write(goal, at: address, in: &machine.memory)
            return 1
        case .loadItemWeights:
            let file = try words.string(2, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.loadItemWeights(handle, file: file, world: world).rawValue
            }
        case .avoidGoalTime:
            let number = try words.integer(2, in: machine.memory)
            let time = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.avoidGoalTime(handle, number: number, world: world)
            }
            return Int32(bitPattern: time.bitPattern)
        case .removeFromAvoidGoals, .setAvoidGoalTime:
            let number = try words.integer(2, in: machine.memory)
            let time = call == .setAvoidGoalTime ? try words.float(3, in: machine.memory) : 0
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                if call == .setAvoidGoalTime {
                    library.setAvoidGoalTime(handle, number: number, time: time, world: world)
                } else {
                    library.removeFromAvoidGoals(handle, number: number, world: world)
                }
                return 0
            }
        default:
            if call == .saveGoalFuzzyLogic { _ = try words.string(2, in: machine.memory) }
            if call == .mutateGoalFuzzyLogic { _ = try words.float(2, in: machine.memory) }
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                Self.performGoalStateCommand(call, handle, library: &library, world: world)
                return 0
            }
        }
    }

    /// Runs a goal call that takes only a goal state and returns nothing.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - handle: The goal state.
    ///   - library: The bot library.
    ///   - world: The library's world.
    private static func performGoalStateCommand(
        _ call: BotIntelligenceCall, _ handle: Int32, library: inout BotLibrary, world: some BotLibraryImport
    ) {
        switch call {
        case .resetGoalState: library.resetGoalState(handle, world: world)
        case .resetAvoidGoals: library.resetAvoidGoals(handle, world: world)
        case .popGoal: library.popGoal(handle, world: world)
        case .emptyGoalStack: library.emptyGoalStack(handle, world: world)
        case .freeItemWeights: library.freeItemWeights(handle, world: world)
        case .freeGoalState: library.freeGoalState(handle, world: world)
        case .mutateGoalFuzzyLogic: library.mutateGoalFuzzyLogic(handle, world: world)
        case .saveGoalFuzzyLogic: library.saveGoalFuzzyLogic(handle, world: world)
        default: library.dumpGoals(handle, world: world)
        }
    }

    /// Answers `BotChooseLTGItem` and `BotChooseNBGItem`, reading the bot's origin, inventory and long-term goal.
    ///
    /// - Parameters:
    ///   - call: ``BotIntelligenceCall/chooseLongTermGoal`` or ``BotIntelligenceCall/chooseNearbyGoal``.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 when a goal was pushed; otherwise, 0.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func chooseGoal(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let handle = try words.integer(1, in: machine.memory)
        let origin = try words.vector(2, in: machine.memory)
        let inventory = try Self.inventory(at: words.address(3, in: machine.memory), in: machine.memory)
        let travelFlags = AASRouteFlags(rawValue: try words.integer(4, in: machine.memory))
        guard call == .chooseNearbyGoal else {
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.chooseLongTermGoal(
                    handle, origin: origin, inventory: inventory, travelFlags: travelFlags, world: world) ? 1 : 0
            }
        }
        let longTermGoal = try words.optionalAddress(5, in: machine.memory).map { (address) throws(VMError.Reason) in
            try Self.goal(at: address, in: machine.memory)
        }
        let maximumTime = try words.float(6, in: machine.memory)
        return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.chooseNearbyGoal(
                handle, origin: origin, inventory: inventory, travelFlags: travelFlags, longTermGoal: longTermGoal,
                maximumTime: maximumTime, world: world) ? 1 : 0
        }
    }

    /// Answers `BotGetLevelItemGoal`, `BotGetNextCampSpotGoal` and `BotGetMapLocationGoal`, which fill some of a
    /// goal's fields.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result: the item's index or -1, the camp spot's number or 0, or 1 or 0.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func performGoalLookup(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let goalIndex = call == .levelItemGoal ? 3 : 2
        let address = try words.address(goalIndex, in: machine.memory)
        var goal = try Self.goal(at: address, in: machine.memory)
        let result: Int32
        switch call {
        case .levelItemGoal:
            let index = try words.integer(1, in: machine.memory)
            let name = try words.string(2, in: machine.memory)
            result = bots.library.levelItemGoal(after: index, named: name, into: &goal)
        case .nextCampSpotGoal:
            result = bots.library.nextCampSpotGoal(after: try words.integer(1, in: machine.memory), into: &goal)
        default:
            result = bots.library.mapLocationGoal(named: try words.string(1, in: machine.memory), into: &goal) ? 1 : 0
        }
        try Self.write(goal, at: address, in: &machine.memory)
        return result
    }

    /// Answers `BotGoalName`, which copies an item's name into the module's buffer as `strncpy` does.
    ///
    /// - Parameters:
    ///   - words: The call's arguments: the goal's number, the buffer and its size.
    ///   - machine: The game module.
    /// - Returns: 0.
    /// - Throws: `VMError.Reason` for a buffer out of the memory.
    private func writeGoalName(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Int32 {
        let number = try words.integer(1, in: machine.memory)
        let buffer = try words.address(2, in: machine.memory)
        let size = Int(try words.integer(3, in: machine.memory))
        guard let name = bots.library.goalName(number) else { return 0 }
        if name.isEmpty {
            try machine.memory.writeBytes([0], at: buffer)
        } else if size > 0 {
            try machine.memory.writeString(name, at: buffer, capacity: size)
        }
        return 0
    }

    /// Reads a goal from the module's memory.
    ///
    /// - Parameters:
    ///   - address: Where the goal starts.
    ///   - memory: The module's memory.
    /// - Returns: The goal.
    /// - Throws: `VMError.Reason.invalidAddress` when it isn't all in the memory.
    static func goal(at address: VMAddress, in memory: borrowing VMMemory) throws(VMError.Reason) -> BotGoal {
        try BotStructureBytes(at: address, count: BotMemoryLayout.Goal.size, in: memory).goal
    }

    /// Writes a goal into the module's memory.
    ///
    /// - Parameters:
    ///   - goal: The goal.
    ///   - address: Where it starts.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason.invalidAddress` when it isn't all in the memory.
    static func write(_ goal: BotGoal, at address: VMAddress, in memory: inout VMMemory) throws(VMError.Reason) {
        var bytes = BotStructureBytes(count: BotMemoryLayout.Goal.size)
        bytes.store(goal)
        try memory.writeBytes(bytes.bytes, at: address)
    }

    /// Reads a bot's inventory, ``inventoryCount`` integers, from the module's memory.
    ///
    /// - Parameters:
    ///   - address: Where it starts.
    ///   - memory: The module's memory.
    /// - Returns: The inventory.
    /// - Throws: `VMError.Reason.invalidAddress` when it isn't all in the memory.
    static func inventory(at address: VMAddress, in memory: borrowing VMMemory) throws(VMError.Reason) -> [Int32] {
        let bytes = try BotStructureBytes(at: address, count: inventoryCount * 4, in: memory)
        return (0..<inventoryCount).map { bytes.integer($0 * 4) }
    }
}
