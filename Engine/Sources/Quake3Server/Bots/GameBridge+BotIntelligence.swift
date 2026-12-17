// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_AI_*` cases)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

/// The game module's calls of the bots' AI, numbered 500 to 574 (`SV_GameSystemCalls`, `sv_game.c`).
extension GameBridge {
    /// Carries out one of the AI's calls.
    ///
    /// Every call is answered: characters (`be_ai_char.c`), chat (`be_ai_chat.c`), the genetic selection
    /// (`be_ai_gen.c`), goals (`be_ai_goal.c`), movement (`be_ai_move.c`) and weapons (`be_ai_weap.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: Its words.
    ///   - machine: The module, which the library's import reaches.
    /// - Returns: The answer: a handle, a number, a float as its bits, or a Boolean.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for an error id's engine
    ///   reports.
    func performIntelligenceCall(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .loadCharacter, .freeCharacter, .characteristicFloat, .boundedCharacteristicFloat,
            .characteristicInteger, .boundedCharacteristicInteger, .characteristicText:
            return try performCharacterCall(call, words, in: &machine)
        case .geneticParentsAndChild:
            return try performGeneticSelection(words, in: &machine)
        case .allocateChatState, .freeChatState, .queueConsoleMessage, .removeConsoleMessage, .nextConsoleMessage,
            .consoleMessageCount, .initialChat, .replyChat, .chatLength, .enterChat, .stringContains, .findMatch,
            .matchVariable, .unifyWhiteSpaces, .replaceSynonyms, .loadChatFile, .setChatGender, .setChatName,
            .initialChatCount, .chatMessage:
            return try performChatCall(call, words, in: &machine)
        case .resetGoalState, .resetAvoidGoals, .pushGoal, .popGoal, .emptyGoalStack, .dumpAvoidGoals,
            .dumpGoalStack, .goalName, .topGoal, .secondGoal, .chooseLongTermGoal, .chooseNearbyGoal,
            .isTouchingGoal, .isItemGoalHidden, .levelItemGoal, .avoidGoalTime, .initialiseLevelItems,
            .updateEntityItems, .loadItemWeights, .freeItemWeights, .saveGoalFuzzyLogic, .allocateGoalState,
            .freeGoalState, .interbreedGoalFuzzyLogic, .mutateGoalFuzzyLogic, .nextCampSpotGoal, .mapLocationGoal,
            .removeFromAvoidGoals, .setAvoidGoalTime:
            return try performGoalCall(call, words, in: &machine)
        case .resetMoveState, .moveToGoal, .moveInDirection, .resetAvoidReachabilities, .resetLastAvoidReachability,
            .reachabilityArea, .movementViewTarget, .allocateMoveState, .freeMoveState, .initialiseMoveState,
            .predictVisiblePosition, .addAvoidSpot:
            return try performMovementCall(call, words, in: &machine)
        case .chooseBestFightWeapon, .weaponInformation, .loadWeaponWeights, .allocateWeaponState, .freeWeaponState,
            .resetWeaponState:
            return try performWeaponCall(call, words, in: &machine)
        }
    }

    /// Carries out one of the character calls (`BotLoadCharacter`, `BotFreeCharacter`, `Characteristic_*`).
    ///
    /// - Parameters:
    ///   - call: The call, one of the seven character calls.
    ///   - words: Its words.
    ///   - machine: The module.
    /// - Returns: The handle for a load, the value for a whole number, a float's bits, or 0.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    private func performCharacterCall(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        if call == .loadCharacter {
            let file = try words.string(1, in: machine.memory)
            let skill = try words.float(2, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.loadCharacter(file, skill: skill, world: world)
            }
        }
        let handle = try words.integer(1, in: machine.memory)
        if call == .freeCharacter {
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.freeCharacter(handle, world: world)
            }
            return 0
        }
        let index = try words.integer(2, in: machine.memory)
        switch call {
        case .characteristicFloat:
            return Self.bits(
                of: try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                    library.characteristicFloat(handle, index, world: world)
                })
        case .boundedCharacteristicFloat:
            let (minimum, maximum) = (try words.float(3, in: machine.memory), try words.float(4, in: machine.memory))
            return Self.bits(
                of: try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                    library.boundedCharacteristicFloat(handle, index, minimum: minimum, maximum: maximum, world: world)
                })
        case .characteristicInteger:
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.characteristicInteger(handle, index, world: world)
            }
        case .boundedCharacteristicInteger:
            let (minimum, maximum) = (
                try words.integer(3, in: machine.memory), try words.integer(4, in: machine.memory)
            )
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.boundedCharacteristicInteger(handle, index, minimum: minimum, maximum: maximum, world: world)
            }
        default:
            let buffer = try words.address(3, in: machine.memory)
            let size = try words.integer(4, in: machine.memory)
            let text = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.characteristicText(handle, index, world: world)
            }
            // id copies `size - 1` bytes and ends the buffer with a zero only when the value is text.
            if let text, size > 0 { try machine.memory.writeString(text, at: buffer, capacity: Int(size)) }
            return 0
        }
    }

    /// Picks two parents and a child from the bots' rankings and writes their numbers
    /// (`GeneticParentsAndChildSelection`).
    ///
    /// - Parameters:
    ///   - words: The number of rankings, their address, and the addresses of the two parents and the child.
    ///   - machine: The module.
    /// - Returns: 1 if they were picked; otherwise, 0, with the three written as 0.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    private func performGeneticSelection(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Int32 {
        let count = try words.integer(1, in: machine.memory)
        var rankings: [Float] = []
        if count > 0 && count <= Int32(GeneticSelection.maximumRankingCount) {
            let bytes = try machine.memory.readBytes(
                at: try words.address(2, in: machine.memory), count: Int(count) * 4)
            rankings = stride(from: 0, to: bytes.count, by: 4).map { offset in
                Float(bitPattern: bytes[offset..<offset + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) })
            }
        } else if count > 0 {
            rankings = Array(repeating: 0, count: Int(count))
        }
        let picked = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            GeneticSelection.parentsAndChild(rankings, random: &library.random) { world.print(.warning, $0) }
        }
        let numbers = [picked?.first ?? 0, picked?.second ?? 0, picked?.child ?? 0]
        for (offset, number) in numbers.enumerated() {
            let address = try words.address(3 + offset, in: machine.memory)
            try machine.memory.writeBytes(
                (0..<4).map { UInt8(truncatingIfNeeded: UInt32(bitPattern: number) >> ($0 * 8)) }, at: address)
        }
        return picked == nil ? 0 : 1
    }

    /// Returns a float's bits as the word a system call answers with (`FloatAsInt`).
    ///
    /// - Parameter value: The float.
    /// - Returns: Its bits.
    private static func bits(of value: Float) -> Int32 { Int32(bitPattern: value.bitPattern) }
}
