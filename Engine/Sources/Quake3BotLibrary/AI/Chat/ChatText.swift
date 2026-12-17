// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`IsWhiteSpace`, `BotRemoveTildes`, `UnifyWhiteSpaces`, `StringContains`,
// `StringContainsWord`, `StringReplaceWords`)

import Quake3Foundation

/// The chat code's routines on text as bytes, kept as id's worked on C strings in place.
///
/// The chat code changes its text in place with `memmove`, and some of id's routines read on from where a move
/// left a pointer, past the text's new end, so the port works on byte buffers the same way: a buffer holds a text
/// up to its first zero byte, and the bytes after it are kept as id's buffer kept them. A byte read past a buffer's
/// end is a zero, as id's zero-filled buffers gave (`Reference/DIFFERENCES.md`). A buffer may be a whole text
/// with no zero at all, such as a word of a synonym list.
///
/// ```swift
/// var text = Array("hello   there ".utf8)
/// ChatText.unifyWhiteSpaces(&text)
/// ChatText.string(text)  // "hello there" as bytes
/// ```
enum ChatText {
    /// The byte that starts and ends a variable or a random string in a chat line (`ESCAPE_CHAR`).
    static let escape: UInt8 = 0x01

    /// Returns the byte at an index of a buffer, or 0 outside it.
    ///
    /// - Parameters:
    ///   - buffer: The buffer.
    ///   - index: The index, which may be negative or past the end.
    /// - Returns: The byte.
    static func byte(_ buffer: [UInt8], _ index: Int) -> UInt8 {
        buffer.indices.contains(index) ? buffer[index] : 0
    }

    /// Returns the number of bytes from an index to the next zero byte (`strlen`).
    ///
    /// - Parameters:
    ///   - buffer: The buffer.
    ///   - start: Where the text starts.
    /// - Returns: The text's length.
    /// - Complexity: O(*n*), where *n* is the length.
    static func length(_ buffer: [UInt8], from start: Int = 0) -> Int {
        var end = start
        while byte(buffer, end) != 0 { end += 1 }
        return end - start
    }

    /// Returns the text of a buffer from an index up to its next zero byte.
    ///
    /// - Parameters:
    ///   - buffer: The buffer.
    ///   - start: Where the text starts.
    /// - Returns: The text's bytes, without the zero.
    static func string(_ buffer: [UInt8], from start: Int = 0) -> [UInt8] {
        (start..<start + length(buffer, from: start)).map { byte(buffer, $0) }
    }

    /// Returns a buffer's text as game text, up to its first zero byte.
    ///
    /// - Parameter buffer: The buffer.
    /// - Returns: The text, one scalar a byte.
    static func text(_ buffer: [UInt8]) -> String { String(gameBytes: string(buffer)) }

    /// Writes a byte into a buffer, growing it with zeros when the index is past its end.
    ///
    /// - Parameters:
    ///   - value: The byte.
    ///   - buffer: The buffer.
    ///   - index: Where it goes, at least 0.
    static func write(_ value: UInt8, into buffer: inout [UInt8], at index: Int) {
        if index >= buffer.count { buffer += [UInt8](repeating: 0, count: index - buffer.count + 1) }
        buffer[index] = value
    }

    /// Copies bytes inside a buffer, as `memmove` does, growing the buffer when they go past its end.
    ///
    /// - Parameters:
    ///   - buffer: The buffer.
    ///   - destination: Where the bytes go.
    ///   - source: Where they come from.
    ///   - count: How many bytes.
    static func move(_ buffer: inout [UInt8], to destination: Int, from source: Int, count: Int) {
        let bytes = (source..<source + count).map { byte(buffer, $0) }
        copy(bytes, into: &buffer, at: destination)
    }

    /// Copies bytes into a buffer, as `memcpy` does, growing it when they go past its end.
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - buffer: The buffer.
    ///   - destination: Where they go.
    static func copy(_ bytes: [UInt8], into buffer: inout [UInt8], at destination: Int) {
        for (offset, value) in bytes.enumerated() { write(value, into: &buffer, at: destination + offset) }
    }

    /// Returns `true` if a byte is white space to the chat code: anything but a letter, a digit or one of
    /// `()?:'/,.[]-_+=`; otherwise, `false` (`IsWhiteSpace`).
    ///
    /// - Parameter value: The byte.
    /// - Returns: Whether it is white space.
    static func isWhiteSpace(_ value: UInt8) -> Bool {
        switch value {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
            UInt8(ascii: "0")...UInt8(ascii: "9"):
            false
        default: !Array("()?:'/,.[]-_+=".utf8).contains(value)
        }
    }

    /// Returns a byte with an ASCII lower-case letter made upper case, as `toupper` does in the C locale.
    ///
    /// - Parameter value: The byte.
    /// - Returns: The byte, upper case.
    static func upper(_ value: UInt8) -> UInt8 {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(value) ? value - 32 : value
    }

    /// Returns `true` if two bytes are the same, with or without case; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - first: The first byte.
    ///   - second: The second byte.
    ///   - caseSensitive: Whether case counts.
    /// - Returns: Whether they are the same.
    private static func same(_ first: UInt8, _ second: UInt8, caseSensitive: Bool) -> Bool {
        caseSensitive ? first == second : upper(first) == upper(second)
    }

    /// Returns `true` if a byte ends a word to the chat code: a space, `.`, `,` or `!`; otherwise, `false`.
    ///
    /// - Parameter value: The byte.
    /// - Returns: Whether it ends a word.
    private static func isWordEnd(_ value: UInt8) -> Bool {
        value == UInt8(ascii: " ") || value == UInt8(ascii: ".") || value == UInt8(ascii: ",")
            || value == UInt8(ascii: "!")
    }

    /// Returns where a text first holds another, counted from `start`, or -1 (`StringContains`).
    ///
    /// - Parameters:
    ///   - text: The text searched.
    ///   - part: The text looked for.
    ///   - caseSensitive: Whether case counts; without it ASCII letters compare as upper case.
    ///   - start: Where in `text` the search starts.
    /// - Returns: The index of the first match from `start`, or -1.
    /// - Complexity: O(*n* × *m*) for texts of lengths *n* and *m*.
    static func contains(_ text: [UInt8], _ part: [UInt8], caseSensitive: Bool, from start: Int = 0) -> Int {
        let last = length(text, from: start) - length(part)
        var index = 0
        while index <= last {
            var offset = 0
            while byte(part, offset) != 0,
                same(byte(text, start + index + offset), byte(part, offset), caseSensitive: caseSensitive)
            {
                offset += 1
            }
            if byte(part, offset) == 0 { return index }
            index += 1
        }
        return -1
    }

    /// Returns where a word stands whole in a text from `start`, or `nil` (`StringContainsWord`).
    ///
    /// The word must start where the text does or after a space, `.`, `,` or `!`, and end where the text does or
    /// at one of them. As in id's code, a candidate is tried at most once for each byte the text holds after
    /// `start` beyond the word's length.
    ///
    /// - Parameters:
    ///   - text: The text searched.
    ///   - start: Where the search starts.
    ///   - word: The word.
    ///   - caseSensitive: Whether case counts.
    /// - Returns: The index in `text` where the word starts.
    static func containsWord(_ text: [UInt8], from start: Int, _ word: [UInt8], caseSensitive: Bool = false) -> Int? {
        let last = length(text, from: start) - length(word)
        var cursor = start
        var index = 0
        while index <= last {
            if index != 0 {
                while byte(text, cursor) != 0 && !isWordEnd(byte(text, cursor)) { cursor += 1 }
                if byte(text, cursor) == 0 { break }
                cursor += 1
            }
            var offset = 0
            while byte(word, offset) != 0,
                same(byte(text, cursor + offset), byte(word, offset), caseSensitive: caseSensitive)
            {
                offset += 1
            }
            if byte(word, offset) == 0 {
                let after = byte(text, cursor + offset)
                if after == 0 || isWordEnd(after) { return cursor }
            }
            index += 1
            cursor += 1
        }
        return nil
    }

    /// Replaces each whole word `synonym` in a buffer with `replacement`, but not where it stands inside a
    /// `replacement` already there (`StringReplaceWords`).
    ///
    /// - Parameters:
    ///   - buffer: The text, changed in place.
    ///   - synonym: The word replaced.
    ///   - replacement: The word put in its place.
    static func replaceWords(_ buffer: inout [UInt8], _ synonym: [UInt8], _ replacement: [UInt8]) {
        var found = containsWord(buffer, from: 0, synonym)
        while let at = found {
            var other = containsWord(buffer, from: 0, replacement)
            while let place = other {
                if place <= at && at < place + replacement.count { break }
                other = containsWord(buffer, from: place + 1, replacement)
            }
            if other == nil {
                let rest = at + synonym.count
                move(&buffer, to: at + replacement.count, from: rest, count: length(buffer, from: rest) + 1)
                copy(replacement, into: &buffer, at: at)
            }
            found = containsWord(buffer, from: at + replacement.count, synonym)
        }
    }

    /// Makes each run of white space in a buffer one space, and removes it at the start and the end
    /// (`UnifyWhiteSpaces`).
    ///
    /// id's code keeps scanning from where a run ended before it moved the rest of the text back, so it can skip
    /// part of the moved text; the port does the same.
    ///
    /// - Parameter buffer: The text, changed in place.
    static func unifyWhiteSpaces(_ buffer: inout [UInt8]) {
        var cursor = 0
        var previous = 0
        while byte(buffer, cursor) != 0 {
            while byte(buffer, cursor) != 0 && isWhiteSpace(byte(buffer, cursor)) { cursor += 1 }
            if cursor > previous {
                if previous > 0 && byte(buffer, cursor) != 0 {
                    write(UInt8(ascii: " "), into: &buffer, at: previous)
                    previous += 1
                }
                if cursor > previous {
                    move(&buffer, to: previous, from: cursor, count: length(buffer, from: cursor) + 1)
                }
            }
            while byte(buffer, cursor) != 0 && !isWhiteSpace(byte(buffer, cursor)) { cursor += 1 }
            previous = cursor
        }
    }

    /// Removes the tildes from a buffer, but not one that follows a removed one (`BotRemoveTildes`).
    ///
    /// - Parameter buffer: The text, changed in place.
    static func removeTildes(_ buffer: inout [UInt8]) {
        var index = 0
        while byte(buffer, index) != 0 {
            if buffer[index] == UInt8(ascii: "~") {
                move(&buffer, to: index, from: index + 1, count: length(buffer, from: index + 1) + 1)
            }
            index += 1
        }
    }
}
