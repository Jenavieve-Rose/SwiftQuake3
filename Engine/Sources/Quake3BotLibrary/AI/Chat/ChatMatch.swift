// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`StringsMatch`, `BotFindMatch`, `BotMatchVariable`), game/be_ai_chat.h
// (`bot_matchvariable_t`, `bot_match_t`)

import Quake3Foundation

/// A console message matched against the chat code's templates, with the kind found and where its variables are
/// (`bot_match_t`).
///
/// The game makes one, has the library fill it with ``BotLibrary/findMatch(_:in:context:)``, then reads the kind
/// and each variable's text with ``BotLibrary/matchVariable(_:_:capacity:world:)``. The library also makes its own
/// while it builds a chat line, holding the line's variables one after another. The bytecode's structure is copied
/// in and out whole, so ``text`` keeps all 256 bytes and a variable keeps a length that the matching leaves alone.
///
/// ```swift
/// var match = ChatMatch()
/// if library.findMatch("Sarge: attack the flag", in: &match, context: 4) {
///     let name = library.matchVariable(match, 0, capacity: 32, world: world)
/// }
/// ```
public struct ChatMatch: Sendable, Equatable {
    /// Where a variable's text is in ``ChatMatch/text`` (`bot_matchvariable_t`).
    public struct Variable: Sendable, Equatable {
        /// The index of the variable's first byte, or a negative number when it has none (`offset`).
        ///
        /// id keeps it in a `char`, so an index past 127 wraps to a negative number, as here.
        public var offset: Int8

        /// The variable's length in bytes (`length`).
        public var length: Int32

        /// Creates a variable.
        ///
        /// - Parameters:
        ///   - offset: The index of its first byte, negative for none.
        ///   - length: Its length in bytes.
        public init(offset: Int8, length: Int32) {
            self.offset = offset
            self.length = length
        }
    }

    /// The size of ``text`` in bytes (`MAX_MESSAGE_SIZE`).
    public static let textCapacity = 256

    /// The message, a zero byte after it, in exactly ``textCapacity`` bytes (`string`).
    public var text: [UInt8]

    /// The kind of message found (`type`, `MSG_*` in `match.h`).
    public var type: Int32

    /// The finer kind found (`subtype`, `ST_*` in `match.h`).
    public var subtype: Int32

    /// The eight variables (`variables`).
    public var variables: [Variable]

    /// Creates a match of all zeros, as id's code clears one with `memset`.
    public init() {
        text = [UInt8](repeating: 0, count: Self.textCapacity)
        type = 0
        subtype = 0
        variables = [Variable](repeating: Variable(offset: 0, length: 0), count: ChatMatchReader.variableCount)
    }

    /// Returns `true` if the text from its start fits a template's pieces, setting the variables of the pieces;
    /// otherwise, `false` (`StringsMatch`).
    ///
    /// Texts must follow each other directly, except after a variable, which takes everything up to the next text
    /// found. A variable at the end takes the rest of the text. A failed match leaves the variables it set.
    ///
    /// - Parameter pieces: The template's pieces.
    /// - Returns: Whether the text fits.
    mutating func matches(_ pieces: [ChatMatchPiece]) -> Bool {
        var lastVariable = -1
        var cursor = 0
        for piece in pieces {
            switch piece {
            case .strings(let strings):
                var found: Int?
                var matched: [UInt8] = []
                for string in strings {
                    if string.isEmpty {
                        found = cursor
                        matched = string
                        break
                    }
                    let index = ChatText.contains(text, string, caseSensitive: false, from: cursor)
                    guard index >= 0 else { continue }
                    if lastVariable >= 0 {
                        variables[lastVariable].length = Int32(cursor + index) - Int32(variables[lastVariable].offset)
                        lastVariable = -1
                        found = cursor + index
                        matched = string
                        break
                    } else if index == 0 {
                        found = cursor
                        matched = string
                        break
                    }
                }
                guard let found else { return false }
                cursor = found + matched.count
            case .variable(let variable):
                variables[variable].offset = Int8(truncatingIfNeeded: cursor)
                lastVariable = variable
            }
        }
        guard lastVariable >= 0 || ChatText.length(text, from: cursor) == 0 else { return false }
        if lastVariable >= 0 {
            // A negative offset makes id read before the text; the port reads zeros there (DIFFERENCES.md).
            variables[lastVariable].length = Int32(ChatText.length(text, from: Int(variables[lastVariable].offset)))
        }
        return true
    }

    /// Returns `true` if a message fits one of the templates of the contexts, keeping the message and setting the
    /// kind and variables found; otherwise, `false` (`BotFindMatch`).
    ///
    /// The message is copied as `strncpy` copies it into 256 bytes, without the line feeds it ends with. Before each
    /// template is tried every variable's offset is set to -1; the lengths are left as they were.
    ///
    /// - Parameters:
    ///   - message: The message's bytes.
    ///   - templates: The templates, in the file's order.
    ///   - context: The contexts to try, a bit for each.
    /// - Returns: Whether a template fits.
    mutating func find(_ message: [UInt8], in templates: [ChatMatchTemplate], context: UInt32) -> Bool {
        let copied = ChatText.string(message).prefix(Self.textCapacity)
        text = Array(copied) + [UInt8](repeating: 0, count: Self.textCapacity - copied.count)
        var end = ChatText.length(text)
        while end > 0 && text[end - 1] == UInt8(ascii: "\n") {
            text[end - 1] = 0
            end -= 1
        }
        for template in templates where template.context & context != 0 {
            for index in variables.indices { variables[index].offset = -1 }
            if matches(template.pieces) {
                type = template.type
                subtype = template.subtype
                return true
            }
        }
        return false
    }

    /// Returns the bytes `BotMatchVariable` writes for a variable into a buffer of `capacity` bytes.
    ///
    /// A variable with text gives at most `capacity - 1` of its bytes, zeros up to `capacity - 1` as `strncpy`
    /// pads, and a zero; one with none gives a single zero.
    ///
    /// - Parameters:
    ///   - variable: The variable, from 0 to 7.
    ///   - capacity: The buffer's size in bytes.
    /// - Returns: The bytes written from the buffer's start.
    func variableBytes(_ variable: Int, capacity: Int) -> [UInt8] {
        let entry = variables[variable]
        guard entry.offset >= 0 else { return [0] }
        var size = capacity
        if Int(entry.length) < size { size = Int(entry.length) + 1 }
        guard size >= 1 else { return [] }
        let copied = ChatText.string(text, from: Int(entry.offset)).prefix(size - 1)
        return Array(copied) + [UInt8](repeating: 0, count: size - copied.count)
    }

    /// Adds a text to the end of the match's text as a variable, as `BotInitialChat` and `BotReplyChat` give the
    /// game's texts to a chat line.
    ///
    /// id appends with `strcat` and never checks the 256 bytes; the port stops at the 255th byte.
    ///
    /// - Parameters:
    ///   - value: The text.
    ///   - variable: The variable, from 0 to 7.
    ///   - index: Where the text starts, the length of all the texts before it; advanced past it.
    mutating func append(_ value: [UInt8], as variable: Int, at index: inout Int) {
        let start = ChatText.length(text)
        for (offset, byte) in value.enumerated() where start + offset < Self.textCapacity - 1 {
            text[start + offset] = byte
        }
        variables[variable] = Variable(offset: Int8(truncatingIfNeeded: index), length: Int32(value.count))
        index += value.count
    }
}
