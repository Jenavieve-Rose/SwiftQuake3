// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_ExpectTokenString`, `PC_ExpectTokenType`, `PC_ExpectAnyToken`,
// `PC_CheckTokenString`, `PC_CheckTokenType`, `PC_SkipUntilString`)

extension PrecompilerSource {
    /// Reads a token that must have certain text, with an error if it hasn't (`PC_ExpectTokenString`).
    ///
    /// ```swift
    /// guard source.expectToken("{") else { return nil }
    /// ```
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
    /// (`PC_ExpectTokenType`).
    ///
    /// A number must have all of `subtype`'s flags; a punctuation mark must be the mark numbered `subtype`.
    ///
    /// ```swift
    /// var token = ScriptToken()
    /// guard source.expectToken(of: .string, subtype: 0, into: &token) else { return nil }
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
            error("expected a \(ScriptLexer.kindName(kind)), found \(token.text)")
            return false
        }
        if token.kind == .number, token.subtype & subtype != subtype {
            error("expected \(ScriptLexer.numberName(NumberFlags(rawValue: subtype))), found \(token.text)")
            return false
        }
        if token.kind == .punctuation, token.subtype != subtype {
            error("found \(token.text)")
            return false
        }
        return true
    }

    /// Reads any token, with an error at the end (`PC_ExpectAnyToken`).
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

    /// Reads the next token if it has certain text, and otherwise makes it the next one read again
    /// (`PC_CheckTokenString`).
    ///
    /// - Parameter text: The text.
    /// - Returns: `true` if the token had the text; otherwise, `false`.
    public mutating func checkToken(_ text: String) -> Bool {
        var token = ScriptToken()
        guard readToken(into: &token) else { return false }
        if token.text == text { return true }
        unreadSourceToken(token)
        return false
    }

    /// Reads the next token if it is of a kind and has a subtype's bits, and otherwise makes it the next one read
    /// again (`PC_CheckTokenType`).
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
        unreadSourceToken(read)
        return false
    }

    /// Reads tokens until one has certain text (`PC_SkipUntilString`).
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
}
