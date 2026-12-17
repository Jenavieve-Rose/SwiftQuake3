// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`bot_randomstring_t`, `bot_randomlist_t`, `BotLoadRandomStrings`,
// `RandomString`)

import Quake3Foundation

/// The named lists of lines the chat code picks one of at random (`rnd.c`), for the `\u{1}r<name>\u{1}` escapes
/// of chat lines.
///
/// The library reads them at the chat code's setup (``read(from:)``) and picks from them as it builds a chat
/// message (``string(named:random:)``) and, with `bot_developer` set, as it checks the lines it loads.
///
/// ```swift
/// let line = randomStrings.string(named: Array("fight_insult".utf8), random: &random)
/// ```
public struct ChatRandomStrings: Sendable, Equatable {
    /// One named list.
    struct List: Sendable, Equatable {
        /// The list's name.
        var name: [UInt8]

        /// Its lines, the last in the file first, as id put each new line at the front (`firstrandomstring`).
        var lines: [[UInt8]]
    }

    /// The lists in the file's order (`randomstrings`).
    var lists: [List] = []

    /// Creates an empty set of lists, as before setup or after a file that couldn't be read.
    public init() {}

    /// Returns a line of the first list with a name that has lines, chosen at random, or `nil` (`RandomString`).
    ///
    /// Each list with the name takes one number from the library's random numbers; a list with no lines gives
    /// nothing, and the next list with the name is tried.
    ///
    /// - Parameters:
    ///   - name: The list's name, compared exactly.
    ///   - random: The library's random numbers.
    /// - Returns: The line.
    func string(named name: [UInt8], random: inout WindowsRandom) -> [UInt8]? {
        for list in lists where list.name == name {
            var index = Int32(truncatingLikeX86: Double(random.nextFraction() * Float(list.lines.count)))
            for line in list.lines {
                index -= 1
                if index < 0 { return line }
            }
        }
        return nil
    }

    /// Returns the lists of a file, or `nil` after a mistake, which the precompiler reports (one pass of
    /// `BotLoadRandomStrings`).
    ///
    /// The file is a list of `name = { line; line; ... }` blocks, each line as ``ChatLineReader`` reads it.
    ///
    /// - Parameter source: The file, read to its end.
    /// - Returns: The lists, or `nil`.
    static func read(from source: inout PrecompilerSource) -> ChatRandomStrings? {
        var strings = ChatRandomStrings()
        var token = ScriptToken()
        while source.readToken(into: &token) {
            guard token.kind == .name else {
                source.error("unknown random \(token.text)")
                return nil
            }
            var list = List(name: token.text.gameBytes, lines: [])
            guard source.expectToken("="), source.expectToken("{") else { return nil }
            while !source.checkToken("}") {
                guard let line = ChatLineReader.read(from: &source) else { return nil }
                list.lines.insert(line, at: 0)
            }
            strings.lists.append(list)
        }
        return strings
    }
}
