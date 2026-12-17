// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`: `BOTLIB_AAS_PREDICT_CLIENT_MOVEMENT`,
// `BOTLIB_AAS_ALTERNATIVE_ROUTE_GOAL`, `BOTLIB_AAS_PREDICT_ROUTE`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

extension GameBridge {
    /// Answers `AAS_PredictClientMovement`, `AAS_AlternativeRouteGoals` and `AAS_PredictRoute`.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 or 0 for the predictions, the number of goals for the alternative routes.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    func performPredictionCall(
        _ call: BotNavigationCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .predictClientMovement: return try predictClientMovement(words, in: &machine)
        case .alternativeRouteGoals: return try alternativeRouteGoals(words, in: &machine)
        default: return try predictRoute(words, in: &machine)
        }
    }

    /// Answers `AAS_PredictClientMovement`, which clears the move and fills it when the prediction ends.
    ///
    /// - Parameters:
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 when the prediction ended normally; 0 when a frame needed too many traces.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func predictClientMovement(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Int32 {
        let address = try words.address(1, in: machine.memory)
        let entity = try words.integer(2, in: machine.memory)
        let origin = try words.vector(3, in: machine.memory)
        let presence = AASPresence(rawValue: try words.integer(4, in: machine.memory))
        let isOnGround = try words.integer(5, in: machine.memory) != 0
        let velocity = try words.vector(6, in: machine.memory)
        let commandMove = try words.vector(7, in: machine.memory)
        let commandFrames = try words.integer(8, in: machine.memory)
        let maximumFrames = try words.integer(9, in: machine.memory)
        let frameTime = try words.float(10, in: machine.memory)
        let stopEvents = AASStopEvents(rawValue: try words.integer(11, in: machine.memory))
        let stopArea = try words.integer(12, in: machine.memory)
        let visualize = try words.integer(13, in: machine.memory) != 0
        let move = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.navigation.predictClientMovement(
                entity: entity, origin: origin, presence: presence, isOnGround: isOnGround, velocity: velocity,
                commandMove: commandMove, commandFrames: commandFrames, maximumFrames: maximumFrames,
                frameTime: frameTime, stopEvents: stopEvents, stopArea: stopArea, visualize: visualize, engine: world)
        }
        var bytes = BotStructureBytes(count: BotMemoryLayout.ClientMove.size)
        bytes.store(move ?? AASClientMove())
        try machine.memory.writeBytes(bytes.bytes, at: address)
        return move == nil ? 0 : 1
    }

    /// Answers `AAS_AlternativeRouteGoals`, writing each goal found.
    ///
    /// - Parameters:
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The number of goals.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func alternativeRouteGoals(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Int32 {
        let start = try words.vector(1, in: machine.memory)
        let startArea = try words.integer(2, in: machine.memory)
        _ = try words.address(3, in: machine.memory)
        let goalArea = try words.integer(4, in: machine.memory)
        let flags = AASRouteFlags(rawValue: try words.integer(5, in: machine.memory))
        let address = try words.address(6, in: machine.memory)
        let maximum = Int(try words.integer(7, in: machine.memory))
        let kinds = AASAlternativeRouteKinds(rawValue: try words.integer(8, in: machine.memory))
        let goals = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.navigation.alternativeRouteGoals(
                from: start, area: startArea, toArea: goalArea, flags: flags, maximum: maximum, kinds: kinds,
                engine: world)
        }
        guard !goals.isEmpty else { return 0 }
        let size = BotMemoryLayout.AlternativeRouteGoal.size
        var bytes = try BotStructureBytes(at: address, count: goals.count * size, in: machine.memory)
        for (index, goal) in goals.enumerated() { bytes.store(goal, at: index * size) }
        try machine.memory.writeBytes(bytes.bytes, at: address)
        return Int32(goals.count)
    }

    /// Answers `AAS_PredictRoute`, which fills the route.
    ///
    /// - Parameters:
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 when the goal was reached; 0 when a stop condition ended the route.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func predictRoute(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Int32 {
        let address = try words.address(1, in: machine.memory)
        let area = try words.integer(2, in: machine.memory)
        let origin = try words.vector(3, in: machine.memory)
        let values = try (4...11).map { (index) throws(VMError.Reason) in try words.integer(index, in: machine.memory) }
        let (reached, route) = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.navigation.predictRoute(
                fromArea: area, origin: origin, toArea: values[0], flags: AASRouteFlags(rawValue: values[1]),
                maximumAreas: values[2], maximumTime: values[3], stopEvents: AASRouteStopEvents(rawValue: values[4]),
                stopContents: AASAreaContents(rawValue: values[5]), stopFlags: AASRouteFlags(rawValue: values[6]),
                stopArea: values[7], engine: world)
        }
        var bytes = try BotStructureBytes(at: address, count: BotMemoryLayout.PredictedRoute.size, in: machine.memory)
        bytes.store(route)
        try machine.memory.writeBytes(bytes.bytes, at: address)
        return reached ? 1 : 0
    }
}
