// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.c (`PS_ExpectTokenString`, `PS_ExpectTokenType`, `PS_ExpectAnyToken`,
// `PS_CheckTokenString`, `PS_CheckTokenType`, `PS_SkipUntilString`, `PS_UnreadLastToken`, `PS_UnreadToken`,
// `ReadSignedFloat`, `ReadSignedInt`, `ScriptSkipTo`, `StripDoubleQuotes`, `StripSingleQuotes`)

import Quake3Foundation

extension ScriptLexer {
    /// Reads a token that must have certain text, with an error if it hasn't (`PS_ExpectTokenString`).
    ///
    /// - Parameter text: The text.
    /// - Returns: `true` if the token was there; otherwise, `false`.
    @discardableResult
    public mutating func expectToken(_ text: String) -> Bool {
        var token = ScriptToken()
        guard readToken(into: &token) else {
            error("couldn't find expected \(text)")
            return false
        }
        guard token.text == text else {
            error("expected \(text), found \(token.text)")
            return false
        }
        return true
    }

    /// Reads a token that must be of a kind, and for a number or punctuation mark of a subtype
    /// (`PS_ExpectTokenType`).
    ///
    /// A number must have all of `subtype`'s flags; a punctuation mark must be the mark numbered `subtype`.
    ///
    /// ```swift
    /// var token = ScriptToken()
    /// guard lexer.expectToken(of: .string, subtype: 0, into: &token) else { return }
    /// ```
    ///
    /// - Parameters:
    ///   - kind: The kind.
    ///   - subtype: The flags a number needs, or the number of a punctuation mark.
    ///   - token: Where the token goes.
    /// - Returns: `true` if such a token was read; otherwise, `false`, with an error.
    @discardableResult
    public mutating func expectToken(of kind: ScriptTokenKind, subtype: Int32, into token: inout ScriptToken) -> Bool {
        guard readToken(into: &token) else {
            error("couldn't read expected token")
            return false
        }
        guard token.kind == kind else {
            error("expected a \(Self.kindName(kind)), found \(token.text)")
            return false
        }
        if token.kind == .number, token.subtype & subtype != subtype {
            error("expected \(Self.numberName(NumberFlags(rawValue: subtype))), found \(token.text)")
            return false
        }
        if token.kind == .punctuation {
            guard subtype >= 0 else {
                error("BUG: wrong punctuation subtype")
                return false
            }
            guard token.subtype == subtype else {
                // id passed a table entry where it meant its text; on its machines the entry at that index printed.
                let cases = Punctuation.allCases
                let name = Int(subtype) < cases.count ? cases[Int(subtype)].text : ""
                error("expected \(name), found \(token.text)")
                return false
            }
        }
        return true
    }

    /// Reads any token, with an error at the end (`PS_ExpectAnyToken`).
    ///
    /// - Parameter token: Where the token goes.
    /// - Returns: `true` if a token was read; otherwise, `false`.
    @discardableResult
    public mutating func expectAnyToken(into token: inout ScriptToken) -> Bool {
        guard readToken(into: &token) else {
            error("couldn't read expected token")
            return false
        }
        return true
    }

    /// Reads the next token if it has certain text, and otherwise goes back to where it started
    /// (`PS_CheckTokenString`).
    ///
    /// Going back restores the position but not the line count, as in id's code.
    ///
    /// - Parameter text: The text.
    /// - Returns: `true` if the token had the text; otherwise, `false`.
    public mutating func checkToken(_ text: String) -> Bool {
        var token = ScriptToken()
        guard readToken(into: &token) else { return false }
        if token.text == text { return true }
        position = lastPosition
        return false
    }

    /// Reads the next token if it is of a kind and has a subtype's flags, and otherwise goes back
    /// (`PS_CheckTokenType`).
    ///
    /// - Parameters:
    ///   - kind: The kind.
    ///   - subtype: The bits the token's subtype must have.
    ///   - token: Where the token goes when it matches.
    /// - Returns: `true` if it matched; otherwise, `false`.
    public mutating func checkToken(of kind: ScriptTokenKind, subtype: Int32, into token: inout ScriptToken) -> Bool {
        var read = ScriptToken()
        guard readToken(into: &read) else { return false }
        if read.kind == kind && read.subtype & subtype == subtype {
            token = read
            return true
        }
        position = lastPosition
        return false
    }

    /// Reads tokens until one has certain text (`PS_SkipUntilString`).
    ///
    /// - Parameter text: The text.
    /// - Returns: `true` if it was found; `false` at the end.
    public mutating func skip(until text: String) -> Bool {
        var token = ScriptToken()
        while readToken(into: &token) {
            if token.text == text { return true }
        }
        return false
    }

    /// Makes the last token read come again (`PS_UnreadLastToken`).
    public mutating func unreadLastToken() { isTokenAvailable = true }

    /// Makes a token the next one read (`PS_UnreadToken`).
    ///
    /// - Parameter token: The token.
    public mutating func unread(_ token: ScriptToken) {
        lastToken = token
        isTokenAvailable = true
    }

    /// Reads a number with an optional minus sign before it (`ReadSignedFloat`).
    ///
    /// - Returns: The value; without a number, the value of whatever was read, with an error.
    public mutating func readSignedFloat() -> Double {
        var token = ScriptToken()
        var sign: Double = 1
        expectAnyToken(into: &token)
        if token.text == "-" {
            sign = -1
            expectToken(of: .number, subtype: 0, into: &token)
        } else if token.kind != .number {
            error("expected float value, found \(token.text)\n")
        }
        return sign * token.floatValue
    }

    /// Reads a whole number with an optional minus sign before it (`ReadSignedInt`).
    ///
    /// - Returns: The value, 32 bits as id's Windows build had it.
    public mutating func readSignedInteger() -> Int32 {
        var token = ScriptToken()
        var sign: Int32 = 1
        expectAnyToken(into: &token)
        if token.text == "-" {
            sign = -1
            expectToken(of: .number, subtype: NumberFlags.integer.rawValue, into: &token)
        } else if token.kind != .number || token.subtype == NumberFlags.float.rawValue {
            error("expected integer value, found \(token.text)\n")
        }
        return sign &* Int32(bitPattern: token.integerValue)
    }

    /// Steps over white space and bytes until text starts (`ScriptSkipTo`).
    ///
    /// - Parameter text: The text, which must not be empty.
    /// - Returns: `true` with the reader at the text; `false` at the end.
    public mutating func skip(to text: String) -> Bool {
        let wanted = Array(text.gameBytes)
        while true {
            guard readWhitespace() else { return false }
            if wanted.indices.allSatisfy({ byte(at: position + $0) == wanted[$0] }) { return true }
            position += 1
        }
    }

    /// Returns the name id's errors give a token kind.
    ///
    /// - Parameter kind: The kind.
    /// - Returns: Its name, empty for no kind.
    static func kindName(_ kind: ScriptTokenKind) -> String {
        switch kind {
        case .none: ""
        case .string: "string"
        case .literal: "literal"
        case .number: "number"
        case .name: "name"
        case .punctuation: "punctuation"
        }
    }

    /// Returns the words id's errors give the flags of an expected number.
    ///
    /// - Parameter flags: The flags.
    /// - Returns: The base, then ` long`, ` unsigned`, ` float` and ` integer` as they apply.
    static func numberName(_ flags: NumberFlags) -> String {
        var name = ""
        for (flag, base) in [
            (NumberFlags.decimal, "decimal"), (.hexadecimal, "hex"), (.octal, "octal"), (.binary, "binary"),
        ]
        where flags.contains(flag) {
            name = base
        }
        for (flag, word) in [
            (NumberFlags.long, " long"), (.unsigned, " unsigned"), (.float, " float"), (.integer, " integer"),
        ]
        where flags.contains(flag) {
            name += word
        }
        return name
    }
}

extension String {
    /// The text without a double quote at its start and one at its end (`StripDoubleQuotes`, `l_script.c`).
    ///
    /// ```swift
    /// "\"grunt\"".withoutDoubleQuotes  // "grunt"
    /// ```
    public var withoutDoubleQuotes: String { stripping(UInt8(ascii: "\"")) }

    /// The text without a single quote at its start and one at its end (`StripSingleQuotes`, `l_script.c`).
    public var withoutSingleQuotes: String { stripping(UInt8(ascii: "'")) }

    /// Returns the text without a quote at its start and one at its end.
    ///
    /// - Parameter quote: The quote.
    /// - Returns: The text without them.
    private func stripping(_ quote: UInt8) -> String {
        var bytes = gameBytes
        if bytes.first == quote { bytes.removeFirst() }
        if bytes.last == quote { bytes.removeLast() }
        return String(gameBytes: bytes)
    }
}
