// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (`trap_BotLoadCharacter`, `trap_BotFreeCharacter`, `trap_Characteristic_*`,
// `trap_GeneticParentsAndChildSelection`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Loads a bot character at a skill (`trap_BotLoadCharacter`).
    ///
    /// - Parameters:
    ///   - file: The character file, such as `bots/sarge_c.c`.
    ///   - skill: The skill, from 1 to 5.
    /// - Returns: The character, or `nil` when it can't be loaded.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func loadBotCharacter(_ file: String, skill: Float) throws(EngineError) -> BotCharacterHandle? {
        let handle = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.loadCharacter(file, skill: skill, world: world)
        }
        return BotCharacterHandle(rawValue: handle)
    }

    /// Frees a bot character (`trap_BotFreeCharacter`).
    ///
    /// - Parameter character: The character.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func freeBotCharacter(_ character: BotCharacterHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.freeCharacter(character?.rawValue ?? 0, world: world)
        }
    }

    /// Returns a character's number for a characteristic, kept within bounds (`trap_Characteristic_BFloat`).
    ///
    /// - Parameters:
    ///   - character: The character.
    ///   - characteristic: The characteristic.
    ///   - minimum: The smallest value to return.
    ///   - maximum: The largest value to return.
    /// - Returns: The number, within the bounds.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func boundedCharacteristicFloat(
        _ character: BotCharacterHandle?, _ characteristic: BotCharacteristic, minimum: Float, maximum: Float
    ) throws(EngineError) -> Float {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.boundedCharacteristicFloat(
                character?.rawValue ?? 0, characteristic.rawValue, minimum: minimum, maximum: maximum, world: world)
        }
    }

    /// Returns a character's whole number for a characteristic, kept within bounds
    /// (`trap_Characteristic_BInteger`).
    ///
    /// - Parameters:
    ///   - character: The character.
    ///   - characteristic: The characteristic.
    ///   - minimum: The smallest value to return.
    ///   - maximum: The largest value to return.
    /// - Returns: The number, within the bounds.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func boundedCharacteristicInteger(
        _ character: BotCharacterHandle?, _ characteristic: BotCharacteristic, minimum: Int32, maximum: Int32
    ) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.boundedCharacteristicInteger(
                character?.rawValue ?? 0, characteristic.rawValue, minimum: minimum, maximum: maximum, world: world)
        }
    }

    /// Returns a character's text for a characteristic, cut to a buffer (`trap_Characteristic_String`).
    ///
    /// - Parameters:
    ///   - character: The character.
    ///   - characteristic: The characteristic.
    ///   - capacity: The size of id's buffer, with its zero byte.
    /// - Returns: The text, empty when the character has none.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func characteristicText(
        _ character: BotCharacterHandle?, _ characteristic: BotCharacteristic, capacity: Int
    ) throws(EngineError) -> String {
        let text = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.characteristicText(character?.rawValue ?? 0, characteristic.rawValue, world: world)
        }
        return String(gameBytes: (text ?? "").gameBytes.prefix(max(capacity - 1, 0)))
    }

    /// Chooses two parents and a child to replace from ranked bots (`trap_GeneticParentsAndChildSelection`).
    ///
    /// - Parameter ranks: Each client slot's rank, -1 for a slot without a bot.
    /// - Returns: The parents' and the child's slots, or `nil` when too few bots are ranked.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func geneticParentsAndChild(ranks: [Float]) throws(EngineError)
        -> (firstParent: Int, secondParent: Int, child: Int)?
    {
        let picked = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            GeneticSelection.parentsAndChild(ranks, random: &library.random) { world.print(.warning, $0) }
        }
        return picked.map { (Int($0.first), Int($0.second), Int($0.child)) }
    }
}
