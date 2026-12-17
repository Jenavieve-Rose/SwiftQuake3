// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_Directive_define`, `PC_Directive_undef`, `PC_DefineFromString`,
// `PC_AddDefine`, `PC_ClearTokenWhiteSpace`)

import Quake3Foundation

extension PrecompilerSource {
    /// Reads a `#define` line: a name, parameters in parentheses right after it, and the tokens of its value
    /// (`PC_Directive_define`).
    ///
    /// A define of a name already defined replaces it, with a warning. The value loses the white space before its
    /// tokens, and any use of the define's own name, with an error.
    ///
    /// - Returns: `true` if the line was read; `false` after an error.
    mutating func defineDirective() -> Bool {
        guard skip <= 0 else { return true }
        var token = ScriptToken()
        guard readLine(into: &token) else {
            error("#define without name")
            return false
        }
        guard token.kind == .name else {
            unreadSourceToken(token)
            error("expected name after #define, found \(token.text)")
            return false
        }
        if let existing = define(named: token.text) {
            if existing.isFixed {
                error("can't redefine \(token.text)")
                return false
            }
            warning("redefinition of \(token.text)")
            unreadSourceToken(token)
            guard undefDirective() else { return false }
        }
        // id adds the define before reading the rest of the line, so the parameter list already sees it.
        var define = PrecompilerDefine(name: token.text)
        add(define)
        defer {
            if var entries = defines[define.name], !entries.isEmpty {
                entries[entries.count - 1] = define
                defines[define.name] = entries
            }
        }
        guard readLine(into: &token) else { return true }
        if !token.hasWhitespaceBefore && token.text == "(" {
            if !checkToken(")") {
                while true {
                    guard readLine(into: &token) else {
                        error("expected define parameter")
                        return false
                    }
                    guard token.kind == .name else {
                        error("invalid define parameter")
                        return false
                    }
                    guard define.parameterIndex(of: token.text) == nil else {
                        error("two the same define parameters")
                        return false
                    }
                    define.parameters.append(Self.withoutWhitespace(token))
                    guard readLine(into: &token) else {
                        error("define parameters not terminated")
                        return false
                    }
                    if token.text == ")" { break }
                    guard token.text == "," else {
                        error("define not terminated")
                        return false
                    }
                }
            }
            guard readLine(into: &token) else { return true }
        }
        repeat {
            if token.kind == .name && token.text == define.name {
                error("recursive define (removed recursion)")
                continue
            }
            define.tokens.append(Self.withoutWhitespace(token))
        } while readLine(into: &token)
        if let first = define.tokens.first, let last = define.tokens.last, first.text == "##" || last.text == "##" {
            error("define with misplaced ##")
            return false
        }
        return true
    }

    /// Reads an `#undef` line and removes the define found first for its name (`PC_Directive_undef`).
    ///
    /// - Returns: `true` if the line was read; `false` after an error.
    mutating func undefDirective() -> Bool {
        guard skip <= 0 else { return true }
        var token = ScriptToken()
        guard readLine(into: &token) else {
            error("undef without name")
            return false
        }
        guard token.kind == .name else {
            unreadSourceToken(token)
            error("expected name, found \(token.text)")
            return false
        }
        if let existing = define(named: token.text) {
            if existing.isFixed {
                warning("can't undef \(token.text)")
            } else {
                defines[token.text]?.removeLast()
                if defines[token.text]?.isEmpty == true { defines[token.text] = nil }
            }
        }
        return true
    }

    /// Returns a token without the white space and line breaks before it (`PC_ClearTokenWhiteSpace`).
    ///
    /// - Parameter token: The token.
    /// - Returns: The token, with ``ScriptToken/whitespaceLength`` and ``ScriptToken/linesCrossed`` zero.
    static func withoutWhitespace(_ token: ScriptToken) -> ScriptToken {
        var token = token
        token.whitespaceLength = 0
        token.linesCrossed = 0
        return token
    }

    /// Returns the define that text gives, written as after `#define`, with the messages reading it gave
    /// (`PC_DefineFromString`).
    ///
    /// The text is read as a script named `*extern`.
    ///
    /// ```swift
    /// let (define, messages) = PrecompilerSource.define(from: "MISSIONPACK 1", environment: environment)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The define's name and value, with one scalar per byte.
    ///   - environment: Where files would come from, which a define never reads.
    /// - Returns: The define, or `nil` if the text has an error; and the errors and warnings.
    static func define(
        from text: String, environment: ScriptEnvironment
    ) -> (define: PrecompilerDefine?, messages: [ScriptMessage]) {
        let script = ScriptLexer(memory: text.gameBytes, name: "*extern")
        var source = PrecompilerSource(script: script, name: "*extern", environment: environment)
        let isDefined = source.defineDirective()
        return (isDefined ? source.defines.values.first?.last : nil, source.messages)
    }

    /// Adds a define written as after `#define` to the source (`PC_AddDefine`).
    ///
    /// - Parameter text: The define's name and value.
    /// - Returns: `true` if the define was made; otherwise, `false`, with its errors in ``messages``.
    @discardableResult
    public mutating func addDefine(_ text: String) -> Bool {
        let (define, defineMessages) = Self.define(from: text, environment: environment)
        messages += defineMessages
        guard let define else { return false }
        add(define)
        return true
    }
}
