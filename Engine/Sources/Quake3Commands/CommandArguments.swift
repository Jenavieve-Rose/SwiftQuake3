// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A console line split into its words (`Cmd_TokenizeString`, `cmd.c`).
///
/// The first word names the command and the rest are its arguments. Words end at whitespace, and a double
/// quote starts a word that runs to the next quote, spaces and semicolons included. `//` ends the line and
/// `/* */` is skipped, except inside quotes. Asking for a word that isn't there gives an empty one, so a
/// command can read an optional argument without checking ``count``.
///
/// ```swift
/// let arguments = CommandArguments(tokenizing: "say \"hello there\" // greeting")
/// arguments[1]     // "hello there"
/// arguments.count  // 2
/// ```
public struct CommandArguments: Equatable, Sendable {
    /// The most words a line is split into (`MAX_STRING_TOKENS`, `q_shared.h`).
    ///
    /// Words beyond it are dropped, since such a line is usually malicious.
    public static let maximumCount = 1024

    /// The size of id's copy of the line in bytes, with its terminating zero (`BIG_INFO_STRING`, `q_shared.h`).
    static let originalSize = 8192

    /// The words, the command's name first.
    public let tokens: [String]

    /// The line as it was typed, cut to 8,191 bytes (`Cmd_Cmd`).
    public let original: String

    /// Splits a line into words.
    ///
    /// - Parameter line: The line. It ends at a zero byte if it holds one, as a C string does.
    public init(tokenizing line: String) {
        let bytes = line.gameBytes.prefix { $0 != 0 }
        var splitter = LineSplitter(bytes: Array(bytes))
        var tokens: [String] = []
        while tokens.count < Self.maximumCount, let token = splitter.next() { tokens.append(token) }
        self.tokens = tokens
        original = String(gameBytes: bytes.prefix(Self.originalSize - 1))
    }

    /// The number of words, the command's name included (`Cmd_Argc`).
    public var count: Int { tokens.count }

    /// The word at a position, or an empty one when there is none (`Cmd_Argv`).
    ///
    /// - Parameter index: The position, where 0 is the command's name.
    public subscript(index: Int) -> String {
        tokens.indices.contains(index) ? tokens[index] : ""
    }

    /// Returns the words from a position to the end, with one space between them (`Cmd_ArgsFrom`).
    ///
    /// Quotes are not put back, so use ``original`` to pass a line on unchanged.
    ///
    /// ```swift
    /// CommandArguments(tokenizing: "say hello   there").joined(from: 1)  // "hello there"
    /// ```
    ///
    /// - Parameter start: The position of the first word. A negative one means 0.
    /// - Returns: The joined words, or an empty text when `start` is past the end.
    public func joined(from start: Int) -> String {
        tokens.dropFirst(max(0, start)).joined(separator: " ")
    }
}

/// A reader that takes one word after another from a line.
private struct LineSplitter: IteratorProtocol {
    /// The line's bytes.
    let bytes: [UInt8]

    /// The position of the next byte.
    var index = 0

    /// Returns a byte near the current position, or zero past the end.
    ///
    /// - Parameter offset: How far ahead to look.
    /// - Returns: The byte.
    private func peek(_ offset: Int = 0) -> UInt8 {
        index + offset < bytes.count ? bytes[index + offset] : 0
    }

    /// Returns `true` if a slash and `second` come next; otherwise, `false`.
    ///
    /// - Parameter second: The byte after the slash.
    /// - Returns: `true` at the start of that kind of comment; otherwise, `false`.
    private func isComment(_ second: UInt8) -> Bool {
        peek() == UInt8(ascii: "/") && peek(1) == second
    }

    /// Returns the next word.
    ///
    /// - Returns: The word without its quotes, or `nil` at the end of the line.
    mutating func next() -> String? {
        guard skipToWord() else { return nil }
        let quote = UInt8(ascii: "\"")
        if peek() == quote {
            index += 1
            let word = bytes[index...].prefix { $0 != quote }
            index = min(word.endIndex + 1, bytes.count)
            return String(gameBytes: word)
        }
        let start = index
        while index < bytes.count, !peek().isGameWhitespace, peek() != quote,
            !isComment(UInt8(ascii: "/")), !isComment(UInt8(ascii: "*"))
        {
            index += 1
        }
        return String(gameBytes: bytes[start..<index])
    }

    /// Moves past whitespace and comments.
    ///
    /// - Returns: `true` if a word follows; `false` at the end of the line.
    private mutating func skipToWord() -> Bool {
        while index < bytes.count {
            if peek().isGameWhitespace {
                index += 1
            } else if isComment(UInt8(ascii: "/")) {
                return false
            } else if isComment(UInt8(ascii: "*")) {
                // id looks for the end from the slash on, so "/*/" is a whole comment.
                while index < bytes.count, peek() != UInt8(ascii: "*") || peek(1) != UInt8(ascii: "/") { index += 1 }
                index = min(index + 2, bytes.count)
            } else {
                return true
            }
        }
        return false
    }
}
