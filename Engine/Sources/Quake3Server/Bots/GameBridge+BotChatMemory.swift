// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_AI_*` chat cases that pass structures and
// buffers); layouts from game/be_ai_chat.h (`bot_match_t`, `bot_matchvariable_t`, `bot_consolemessage_t`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

/// The chat calls that read or write the module's structures and text buffers in place.
extension GameBridge {
    /// Finds the template a message fits and fills the module's `bot_match_t` (`BotFindMatch`).
    ///
    /// The match is read whole first, so the bytes id's code leaves alone (the variables' padding, and the
    /// lengths of the variables a template doesn't reach) go back as they were.
    ///
    /// - Parameters:
    ///   - words: The message, the match's address and the contexts.
    ///   - machine: The module.
    /// - Returns: `true` if a template fits; otherwise, `false`.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    func findMatch(_ words: BotCallArguments, in machine: inout VirtualMachine) throws -> Bool {
        let message = try words.string(1, in: machine.memory)
        let address = try words.address(2, in: machine.memory)
        let context = try words.integer(3, in: machine.memory)
        var bytes = try machine.memory.readBytes(at: address, count: BotMemoryLayout.Match.size)
        var match = Self.match(from: bytes)
        let isFound = try withBotLibrary(in: &machine) { library, _ throws(EngineError) in
            library.findMatch(message, in: &match, context: context)
        }
        Self.store(match, in: &bytes)
        try machine.memory.writeBytes(bytes, at: address)
        return isFound
    }

    /// Copies the text of a match's variable into the module's buffer (`BotMatchVariable`).
    ///
    /// - Parameters:
    ///   - words: The match's address, the variable, the buffer's address and its size.
    ///   - machine: The module.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    func matchVariable(_ words: BotCallArguments, in machine: inout VirtualMachine) throws {
        let address = try words.address(1, in: machine.memory)
        let variable = try words.integer(2, in: machine.memory)
        let buffer = try words.address(3, in: machine.memory)
        let size = try words.integer(4, in: machine.memory)
        let match = Self.match(from: try machine.memory.readBytes(at: address, count: BotMemoryLayout.Match.size))
        let bytes = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.matchVariableBytes(match, variable, capacity: Int(size), world: world)
        }
        try machine.memory.writeBytes(bytes, at: buffer)
    }

    /// Changes a text of the module in place: unifies its white space (`UnifyWhiteSpaces`) or replaces its
    /// synonyms (`BotReplaceSynonyms`).
    ///
    /// The text is read up to and including its zero byte, and written back as the library leaves it; a
    /// replacement longer than its word writes past the old zero byte, as id's code did.
    ///
    /// - Parameters:
    ///   - call: ``BotIntelligenceCall/unifyWhiteSpaces`` or ``BotIntelligenceCall/replaceSynonyms``.
    ///   - words: The text's address, and for synonyms the contexts.
    ///   - machine: The module.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    func changeTextInPlace(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws {
        let address = try words.address(1, in: machine.memory)
        var text = try machine.memory.string(at: address).gameBytes + [0]
        if call == .unifyWhiteSpaces {
            BotLibrary.unifyWhiteSpaces(in: &text)
        } else {
            let context = try words.integer(2, in: machine.memory)
            try withBotLibrary(in: &machine) { library, _ throws(EngineError) in
                library.replaceSynonyms(in: &text, context: context)
            }
        }
        try machine.memory.writeBytes(text, at: address)
    }

    /// Returns a console message as the module's `bot_consolemessage_t` holds it.
    ///
    /// The text is zero-padded to its 256 bytes as `strncpy` left it. The links to the previous and next
    /// messages, which id copied as the library's own pointers, are 0.
    ///
    /// - Parameter message: The message.
    /// - Returns: The structure's 276 bytes.
    static func bytes(of message: BotConsoleMessage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: BotMemoryLayout.ConsoleMessage.size)
        write(message.handle, into: &bytes, at: BotMemoryLayout.ConsoleMessage.handle)
        write(Int32(bitPattern: message.time.bitPattern), into: &bytes, at: BotMemoryLayout.ConsoleMessage.time)
        write(message.type, into: &bytes, at: BotMemoryLayout.ConsoleMessage.type)
        let text = message.text.gameBytes.prefix(BotConsoleMessage.textCapacity - 1)
        bytes.replaceSubrange(
            BotMemoryLayout.ConsoleMessage.message..<BotMemoryLayout.ConsoleMessage.message + text.count, with: text)
        return bytes
    }

    /// Returns the match a module's `bot_match_t` holds.
    ///
    /// - Parameter bytes: The structure's 328 bytes.
    /// - Returns: The match.
    private static func match(from bytes: [UInt8]) -> ChatMatch {
        var match = ChatMatch()
        let text = BotMemoryLayout.Match.text
        match.text = Array(bytes[text..<text + ChatMatch.textCapacity])
        match.type = integer(in: bytes, at: BotMemoryLayout.Match.type)
        match.subtype = integer(in: bytes, at: BotMemoryLayout.Match.subtype)
        match.variables = match.variables.indices.map { index in
            let start = BotMemoryLayout.Match.variables + index * BotMemoryLayout.MatchVariable.size
            return ChatMatch.Variable(
                offset: Int8(bitPattern: bytes[start + BotMemoryLayout.MatchVariable.offset]),
                length: integer(in: bytes, at: start + BotMemoryLayout.MatchVariable.length))
        }
        return match
    }

    /// Writes a match's fields over a module's `bot_match_t`, leaving its padding bytes as they were.
    ///
    /// - Parameters:
    ///   - match: The match.
    ///   - bytes: The structure's 328 bytes, changed in place.
    private static func store(_ match: ChatMatch, in bytes: inout [UInt8]) {
        let text = BotMemoryLayout.Match.text
        bytes.replaceSubrange(text..<text + ChatMatch.textCapacity, with: match.text.prefix(ChatMatch.textCapacity))
        write(match.type, into: &bytes, at: BotMemoryLayout.Match.type)
        write(match.subtype, into: &bytes, at: BotMemoryLayout.Match.subtype)
        for (index, variable) in match.variables.enumerated() {
            let start = BotMemoryLayout.Match.variables + index * BotMemoryLayout.MatchVariable.size
            bytes[start + BotMemoryLayout.MatchVariable.offset] = UInt8(bitPattern: variable.offset)
            write(variable.length, into: &bytes, at: start + BotMemoryLayout.MatchVariable.length)
        }
    }

    /// Returns the little-endian whole number at an offset of a structure's bytes.
    ///
    /// - Parameters:
    ///   - bytes: The structure's bytes.
    ///   - offset: The number's first byte.
    /// - Returns: The number.
    private static func integer(in bytes: [UInt8], at offset: Int) -> Int32 {
        Int32(bitPattern: bytes[offset..<offset + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) })
    }

    /// Writes a whole number little-endian at an offset of a structure's bytes.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - bytes: The structure's bytes, changed in place.
    ///   - offset: The number's first byte.
    private static func write(_ value: Int32, into bytes: inout [UInt8], at offset: Int) {
        for index in 0..<4 {
            bytes[offset + index] = UInt8(truncatingIfNeeded: UInt32(bitPattern: value) >> (index * 8))
        }
    }
}
