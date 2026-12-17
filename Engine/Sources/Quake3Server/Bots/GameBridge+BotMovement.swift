// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_AI_*` movement and weapon cases)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

extension GameBridge {
    /// Answers one of the movement AI's calls (`be_ai_move.c` through `SV_GameSystemCalls`).
    ///
    /// - Parameters:
    ///   - call: The call: one of the movement cases.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result, 0 for one that has none.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    func performMovementCall(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .allocateMoveState:
            return try withBotLibrary(in: &machine) { library, _ throws(EngineError) in library.allocateMoveState() }
        case .moveToGoal:
            let resultAddress = try words.address(1, in: machine.memory)
            let handle = try words.integer(2, in: machine.memory)
            let goal = try words.optionalAddress(3, in: machine.memory).map { (address) throws(VMError.Reason) in
                try Self.goal(at: address, in: machine.memory)
            }
            let travelFlags = AASRouteFlags(rawValue: try words.integer(4, in: machine.memory))
            let result = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.moveToGoal(handle, goal: goal, travelFlags: travelFlags, world: world)
            }
            var bytes = try BotStructureBytes(
                at: resultAddress, count: BotMemoryLayout.MoveResult.size, in: machine.memory)
            bytes.store(result)
            try machine.memory.writeBytes(bytes.bytes, at: resultAddress)
            return 0
        case .reachabilityArea:
            let origin = try words.vector(1, in: machine.memory)
            let client = try words.integer(2, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.reachabilityArea(at: origin, client: client, world: world)
            }
        case .predictVisiblePosition:
            return try predictVisiblePosition(words, in: &machine)
        default:
            return try performMoveStateCall(call, try words.integer(1, in: machine.memory), words, in: &machine)
        }
    }

    /// Answers a movement call whose first argument is a move state.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - handle: The move state.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result, 0 for one that has none.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func performMoveStateCall(
        _ call: BotIntelligenceCall, _ handle: Int32, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .moveInDirection, .addAvoidSpot:
            let vector = try words.vector(2, in: machine.memory)
            let number = try words.float(3, in: machine.memory)
            let kind = try words.integer(4, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                if call == .addAvoidSpot {
                    library.addAvoidSpot(handle, origin: vector, radius: number, kind: kind, world: world)
                    return 0
                }
                return library.moveInDirection(
                    handle, direction: vector, speed: number, type: BotMovementType(rawValue: kind), world: world)
                    ? 1 : 0
            }
        case .movementViewTarget:
            let goal = try words.optionalAddress(2, in: machine.memory).map { (address) throws(VMError.Reason) in
                try Self.goal(at: address, in: machine.memory)
            }
            let travelFlags = AASRouteFlags(rawValue: try words.integer(3, in: machine.memory))
            let lookAhead = try words.float(4, in: machine.memory)
            let targetAddress = try words.address(5, in: machine.memory)
            var target = try machine.memory.vector(at: targetAddress)
            let found = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.movementViewTarget(
                    handle, goal: goal, travelFlags: travelFlags, lookAhead: lookAhead, target: &target, world: world)
            }
            try machine.memory.writeVector(target, at: targetAddress)
            return found ? 1 : 0
        case .initialiseMoveState:
            let initial = try BotStructureBytes(
                at: words.address(2, in: machine.memory), count: BotMemoryLayout.InitialMove.size, in: machine.memory
            ).initialMove
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.initializeMoveState(handle, initial, world: world)
                return 0
            }
        default:
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                switch call {
                case .resetMoveState: library.resetMoveState(handle, world: world)
                case .resetAvoidReachabilities: library.resetAvoidReachabilities(handle, world: world)
                case .resetLastAvoidReachability: library.resetLastAvoidReachability(handle, world: world)
                default: library.freeMoveState(handle, world: world)
                }
                return 0
            }
        }
    }

    /// Answers `BotPredictVisiblePosition`, writing the target only when one is found.
    ///
    /// - Parameters:
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 when a position was found; otherwise, 0.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func predictVisiblePosition(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Int32 {
        let origin = try words.vector(1, in: machine.memory)
        let area = try words.integer(2, in: machine.memory)
        let goal = try words.optionalAddress(3, in: machine.memory).map { (address) throws(VMError.Reason) in
            try Self.goal(at: address, in: machine.memory)
        }
        let travelFlags = AASRouteFlags(rawValue: try words.integer(4, in: machine.memory))
        let targetAddress = try words.address(5, in: machine.memory)
        let target = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.predictVisiblePosition(
                origin: origin, area: area, goal: goal, travelFlags: travelFlags, world: world)
        }
        guard let target else { return 0 }
        try machine.memory.writeVector(target, at: targetAddress)
        return 1
    }

    /// Answers one of the weapon AI's calls (`be_ai_weap.c` through `SV_GameSystemCalls`).
    ///
    /// - Parameters:
    ///   - call: The call: one of the weapon cases.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result, 0 for one that has none.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    func performWeaponCall(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        if call == .allocateWeaponState {
            return try withBotLibrary(in: &machine) { library, _ throws(EngineError) in library.allocateWeaponState() }
        }
        let handle = try words.integer(1, in: machine.memory)
        switch call {
        case .chooseBestFightWeapon:
            let inventory = try Self.inventory(at: words.address(2, in: machine.memory), in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.chooseBestFightWeapon(handle, inventory: inventory, world: world)
            }
        case .weaponInformation:
            let weapon = try words.integer(2, in: machine.memory)
            let address = try words.address(3, in: machine.memory)
            let information = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.weaponInformation(handle, weapon: weapon, world: world)
            }
            guard let information else { return 0 }
            var bytes = BotStructureBytes(count: BotMemoryLayout.WeaponInformation.size)
            bytes.store(information)
            try machine.memory.writeBytes(bytes.bytes, at: address)
            return 0
        case .loadWeaponWeights:
            let file = try words.string(2, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.loadWeaponWeights(handle, file: file, world: world).rawValue
            }
        default:
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                if call == .freeWeaponState {
                    library.freeWeaponState(handle, world: world)
                } else {
                    library.resetWeaponState(handle, world: world)
                }
                return 0
            }
        }
    }
}
