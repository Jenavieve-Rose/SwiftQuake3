// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.c (`PS_ReadEscapeCharacter`, `PS_ReadString`, `PS_ReadName`, `PS_ReadNumber`,
// `NumberValue`, `PS_ReadPunctuation`, `PS_ReadPrimitive`, `PS_CreatePunctuationTable`)

import Quake3Foundation

extension ScriptLexer {
    /// The punctuation marks that start with each byte, longest first (`punctuationtable`,
    /// `PS_CreatePunctuationTable`).
    ///
    /// For each first byte the marks keep the order of id's table among those of one length, as id's insertion
    /// did.
    static let punctuationTable: [[Punctuation]] = {
        var table = [[Punctuation]](repeating: [], count: 256)
        for mark in Punctuation.allCases {
            let first = Int(mark.text.utf8.first ?? 0)
            let index = table[first].firstIndex { $0.text.utf8.count < mark.text.utf8.count } ?? table[first].count
            table[first].insert(mark, at: index)
        }
        return table
    }()

    /// Reads a backslash and the character it stands for (`PS_ReadEscapeCharacter`).
    ///
    /// `\x` takes hexadecimal digits, in which any letter counts, and a backslash before decimal digits takes a
    /// decimal code, not an octal one. A code above 255 is 255, with a warning. An unknown escape gives a zero byte
    /// and an error, and the character after the backslash is read again as itself.
    ///
    /// - Returns: The character.
    mutating func readEscapeCharacter() -> UInt8 {
        position += 1
        let code: Int32
        switch current {
        case UInt8(ascii: "\\"): code = 0x5C
        case UInt8(ascii: "n"): code = 0x0A
        case UInt8(ascii: "r"): code = 0x0D
        case UInt8(ascii: "t"): code = 0x09
        case UInt8(ascii: "v"): code = 0x0B
        case UInt8(ascii: "b"): code = 0x08
        case UInt8(ascii: "f"): code = 0x0C
        case UInt8(ascii: "a"): code = 0x07
        case UInt8(ascii: "'"): code = 0x27
        case UInt8(ascii: "\""): code = 0x22
        case UInt8(ascii: "?"): code = 0x3F
        case UInt8(ascii: "x"):
            position += 1
            code = readEscapeCode(radix: 16)
        default:
            if !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(current) { error("unknown escape char") }
            code = readEscapeCode(radix: 10)
        }
        position += 1
        return UInt8(truncatingIfNeeded: code)
    }

    /// Reads the digits of a numbered escape and leaves the reader on its last digit.
    ///
    /// - Parameter radix: 16 for `\x`, where any letter is a digit from 10 up; 10 for a decimal code.
    /// - Returns: The code, at most 255.
    private mutating func readEscapeCode(radix: Int32) -> Int32 {
        var value: Int32 = 0
        while true {
            let byte = Int32(current)
            let digit: Int32
            if (48...57).contains(byte) {
                digit = byte - 48
            } else if radix == 16, (65...90).contains(byte) {
                digit = byte - 65 + 10
            } else if radix == 16, (97...122).contains(byte) {
                digit = byte - 97 + 10
            } else {
                break
            }
            value = radix == 16 ? (value &<< 4) &+ digit : value &* 10 &+ digit
            position += 1
        }
        position -= 1
        if value > 0xFF {
            warning("too large value in escape character")
            value = 0xFF
        }
        return value
    }

    /// Reads a string or literal, quotes included, joining strings that only white space separates
    /// (`PS_ReadString`).
    ///
    /// The subtype is the length in bytes, both quotes counted. An escape that gives a zero byte ends the text as
    /// id's string functions see it, though it counts in the length.
    ///
    /// - Parameters:
    ///   - token: The token, whose kind becomes ``ScriptTokenKind/string`` or ``ScriptTokenKind/literal``.
    ///   - quote: The quote that opens and closes it.
    /// - Returns: `true` if it was read; `false` after an error.
    mutating func readString(into token: inout ScriptToken, quote: UInt8) -> Bool {
        token.kind = quote == UInt8(ascii: "\"") ? .string : .literal
        var text = [quote]
        position += 1
        defer { token.text = String(gameBytes: text.prefix { $0 != 0 }) }
        while true {
            if text.count >= ScriptToken.maximumLength - 2 {
                error("string longer than MAX_TOKEN = \(ScriptToken.maximumLength)")
                return false
            }
            if current == UInt8(ascii: "\\") && !flags.contains(.noStringEscapes) {
                text.append(readEscapeCharacter())
            } else if current == quote {
                position += 1
                if flags.contains(.noStringWhitespace) { break }
                let (savedPosition, savedLine) = (position, line)
                guard readWhitespace(), current == quote else {
                    (position, line) = (savedPosition, savedLine)
                    break
                }
                position += 1
            } else if current == 0 {
                error("missing trailing quote")
                return false
            } else if current == UInt8(ascii: "\n") {
                error("newline inside string \(String(gameBytes: text.prefix { $0 != 0 }))")
                return false
            } else {
                text.append(current)
                position += 1
            }
        }
        text.append(quote)
        token.subtype = Int32(text.count)
        return true
    }

    /// Reads a name (`PS_ReadName`); the subtype is its length.
    ///
    /// - Parameter token: The token, whose kind becomes ``ScriptTokenKind/name``.
    /// - Returns: `true` if it was read; `false` for a name of 1,024 bytes or more.
    mutating func readName(into token: inout ScriptToken) -> Bool {
        token.kind = .name
        var text: [UInt8] = []
        defer { token.text = String(gameBytes: text) }
        repeat {
            text.append(current)
            position += 1
            if text.count >= ScriptToken.maximumLength {
                error("name longer than MAX_TOKEN = \(ScriptToken.maximumLength)")
                return false
            }
        } while Self.isNameStart(current) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(current)
        token.subtype = Int32(text.count)
        return true
    }

    /// Reads a mark from id's table, the longest that matches before the script's end (`PS_ReadPunctuation`).
    ///
    /// - Parameter token: The token, whose kind becomes ``ScriptTokenKind/punctuation``.
    /// - Returns: `true` if a mark was read; otherwise, `false`.
    mutating func readPunctuation(into token: inout ScriptToken) -> Bool {
        for mark in Self.punctuationTable[Int(current)] {
            let text = Array(mark.text.utf8)
            guard position + text.count <= end,
                text.indices.allSatisfy({ byte(at: position + $0) == text[$0] })
            else { continue }
            token.text = mark.text
            position += text.count
            token.kind = .punctuation
            token.subtype = mark.rawValue
            return true
        }
        return false
    }

    /// Reads everything up to white space or a semicolon as one token of no kind (`PS_ReadPrimitive`).
    ///
    /// - Parameter token: The token.
    /// - Returns: `true` if it was read; `false` for one of more than 1,024 bytes.
    mutating func readPrimitive(into token: inout ScriptToken) -> Bool {
        var text: [UInt8] = []
        while !Self.isWhitespace(current) && current != UInt8(ascii: ";") {
            if text.count >= ScriptToken.maximumLength {
                token.text = String(gameBytes: text)
                error("primitive token longer than MAX_TOKEN = \(ScriptToken.maximumLength)")
                return false
            }
            text.append(current)
            position += 1
        }
        token.text = String(gameBytes: text)
        lastToken = token
        return true
    }
}
