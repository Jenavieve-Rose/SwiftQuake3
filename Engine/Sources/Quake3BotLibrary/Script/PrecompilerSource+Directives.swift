// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_ReadDirective`, `PC_ReadDollarDirective`, `PC_Directive_*`,
// `PC_DollarDirective_*`, `PC_ConvertPath`, `UnreadSignToken`)

import Quake3Foundation

extension PrecompilerSource {
    /// Reads a directive's name after `#` and runs the directive (`PC_ReadDirective`).
    ///
    /// Directives run while text is skipped too: `#define`, `#undef` and `#include` then do nothing, but `#if` still
    /// evaluates its condition.
    ///
    /// - Returns: `true` if the directive ran; `false` after an error.
    mutating func readDirective() -> Bool {
        var token = ScriptToken()
        guard readSourceToken(into: &token) else {
            error("found # without name")
            return false
        }
        if token.linesCrossed > 0 {
            unreadSourceToken(token)
            error("found # at end of line")
            return false
        }
        if token.kind == .name {
            switch token.text {
            case "if": return ifDirective()
            case "ifdef": return ifDefinedDirective(.ifdef)
            case "ifndef": return ifDefinedDirective(.ifndef)
            case "elif": return elifDirective()
            case "else": return elseDirective()
            case "endif": return endifDirective()
            case "include": return includeDirective()
            case "define": return defineDirective()
            case "undef": return undefDirective()
            case "line":
                error("#line directive not supported")
                return false
            case "error":
                var message = ScriptToken()
                _ = readSourceToken(into: &message)
                error("#error directive: \(message.text)")
                return false
            case "pragma":
                warning("#pragma directive not supported")
                while readLine(into: &token) {}
                return true
            case "eval": return evalDirective(isFloat: false, isDollar: false)
            case "evalfloat": return evalDirective(isFloat: true, isDollar: false)
            default: break
            }
        }
        error("unknown precompiler directive \(token.text)")
        return false
    }

    /// Reads a directive's name after `$` and runs `$evalint` or `$evalfloat` (`PC_ReadDollarDirective`).
    ///
    /// - Returns: `true` if the directive ran; `false` after an error.
    mutating func readDollarDirective() -> Bool {
        var token = ScriptToken()
        guard readSourceToken(into: &token) else {
            error("found $ without name")
            return false
        }
        if token.linesCrossed > 0 {
            unreadSourceToken(token)
            error("found $ at end of line")
            return false
        }
        if token.kind == .name && token.text == "evalint" { return evalDirective(isFloat: false, isDollar: true) }
        if token.kind == .name && token.text == "evalfloat" { return evalDirective(isFloat: true, isDollar: true) }
        unreadSourceToken(token)
        error("unknown precompiler directive \(token.text)")
        return false
    }

    /// Reads an `#include` line and puts the file on the stack (`PC_Directive_include`).
    ///
    /// A name in quotes is looked for below the base folder, then after ``includePath``; a name in `<` and `>`
    /// only after ``includePath``.
    ///
    /// - Returns: `true` if the file was included or the line skipped; `false` after an error.
    mutating func includeDirective() -> Bool {
        guard skip <= 0 else { return true }
        var token = ScriptToken()
        guard readSourceToken(into: &token), token.linesCrossed <= 0 else {
            error("#include without file name")
            return false
        }
        var path = ""
        var script: ScriptLexer?
        if token.kind == .string {
            let name = Self.convertedPath(token.text.withoutDoubleQuotes)
            script = environment.loadScript(name)
            if script == nil {
                path = includePath + name
                script = environment.loadScript(path)
            }
        } else if token.kind == .punctuation && token.text.hasPrefix("<") {
            path = includePath
            while readSourceToken(into: &token) {
                if token.linesCrossed > 0 {
                    unreadSourceToken(token)
                    break
                }
                if token.kind == .punctuation && token.text.hasPrefix(">") { break }
                path += token.text
            }
            if !token.text.hasPrefix(">") { warning("#include missing trailing >") }
            guard !path.isEmpty else {
                error("#include without file name between < >")
                return false
            }
            path = Self.convertedPath(path)
            script = environment.loadScript(path)
        } else {
            error("#include without file name")
            return false
        }
        guard let script else {
            error("file \(path) not found")
            return false
        }
        push(script)
        return true
    }

    /// Returns a path with each run of slashes and backslashes made one slash (`PC_ConvertPath`).
    ///
    /// id's Windows build made them backslashes, which its file system read as slashes.
    ///
    /// ```swift
    /// PrecompilerSource.convertedPath("ui\\\\menus//main.menu")  // "ui/menus/main.menu"
    /// ```
    ///
    /// - Parameter path: The path.
    /// - Returns: The path with single slashes.
    static func convertedPath(_ path: String) -> String {
        var bytes: [UInt8] = []
        let isSeparator = { (byte: UInt8) in byte == UInt8(ascii: "/") || byte == UInt8(ascii: "\\") }
        for byte in path.gameBytes {
            if isSeparator(byte) {
                if let last = bytes.last, last == UInt8(ascii: "/") { continue }
                bytes.append(UInt8(ascii: "/"))
            } else {
                bytes.append(byte)
            }
        }
        return String(gameBytes: bytes)
    }

    /// Reads an `#ifdef` or `#ifndef` line and opens its condition (`PC_Directive_if_def`).
    ///
    /// - Parameter kind: ``IndentKind/ifdef`` or ``IndentKind/ifndef``.
    /// - Returns: `true` if the condition was opened; `false` after an error.
    mutating func ifDefinedDirective(_ kind: IndentKind) -> Bool {
        var token = ScriptToken()
        guard readLine(into: &token) else {
            error("#ifdef without name")
            return false
        }
        guard token.kind == .name else {
            unreadSourceToken(token)
            error("expected name after #ifdef, found \(token.text)")
            return false
        }
        pushIndent(kind, skips: (kind == .ifdef) == (define(named: token.text) == nil))
        return true
    }

    /// Reads an `#if` line and opens its condition (`PC_Directive_if`).
    ///
    /// - Returns: `true` if the condition was opened; `false` after an error.
    mutating func ifDirective() -> Bool {
        guard let value = evaluate(isInteger: true) else { return false }
        pushIndent(.if, skips: value.integer == 0)
        return true
    }

    /// Reads an `#elif` line and replaces the condition it continues (`PC_Directive_elif`).
    ///
    /// As in id's code, the new condition doesn't depend on whether an earlier part of the chain was taken.
    ///
    /// - Returns: `true` if the condition was replaced; `false` after an error.
    mutating func elifDirective() -> Bool {
        let (kind, _) = popIndent()
        guard let kind, kind != .else else {
            error("misplaced #elif")
            return false
        }
        guard let value = evaluate(isInteger: true) else { return false }
        pushIndent(.elif, skips: value.integer == 0)
        return true
    }

    /// Reads an `#else` line and replaces the condition with its opposite (`PC_Directive_else`).
    ///
    /// - Returns: `true` if the condition was replaced; `false` after an error.
    mutating func elseDirective() -> Bool {
        let (kind, skips) = popIndent()
        guard let kind else {
            error("misplaced #else")
            return false
        }
        guard kind != .else else {
            error("#else after #else")
            return false
        }
        pushIndent(.else, skips: !skips)
        return true
    }

    /// Reads an `#endif` line and closes the condition (`PC_Directive_endif`).
    ///
    /// - Returns: `true` if a condition of the script was closed; otherwise, `false`.
    mutating func endifDirective() -> Bool {
        guard popIndent().kind != nil else {
            error("misplaced #endif")
            return false
        }
        return true
    }

    /// Evaluates an `#eval`, `#evalfloat`, `$evalint` or `$evalfloat` and makes its value the next token read
    /// (`PC_Directive_eval`, `PC_Directive_evalfloat`, `PC_DollarDirective_evalint`, `PC_DollarDirective_evalfloat`).
    ///
    /// The number is the value's magnitude, `%d` or `%1.2f`, with a `-` token before it for a negative value. Only
    /// the `$` forms give the number token its values; id left those of the `#` forms as the stack had them, and the
    /// port makes them zero.
    ///
    /// - Parameters:
    ///   - isFloat: Whether the expression is worked out in floating point.
    ///   - isDollar: Whether it is the `$` form, which reads `( … )` across lines rather than the rest of the line.
    /// - Returns: `true` if the expression was evaluated; `false` after an error.
    mutating func evalDirective(isFloat: Bool, isDollar: Bool) -> Bool {
        let evaluated = isDollar ? evaluateDollar(isInteger: !isFloat) : evaluate(isInteger: !isFloat)
        guard let value = evaluated else { return false }
        var token = ScriptToken()
        token.line = line
        token.kind = .number
        let isNegative: Bool
        if isFloat {
            token.text = abs(value.float).fixedPointText(fractionDigits: 2)
            token.subtype = NumberFlags([.float, .long, .decimal]).rawValue
            if isDollar {
                token.integerValue = WindowsConversion.unsignedLong(value.float)
                token.floatValue = value.float
            }
            isNegative = value.float < 0
        } else {
            token.text = "\(value.integer < 0 ? 0 &- value.integer : value.integer)"
            token.subtype = NumberFlags([.integer, .long, .decimal]).rawValue
            if isDollar {
                token.integerValue = UInt32(bitPattern: value.integer)
                token.floatValue = Double(value.integer)
            }
            isNegative = value.integer < 0
        }
        unreadSourceToken(token)
        if isNegative {
            var sign = ScriptToken()
            sign.line = line
            sign.text = "-"
            sign.kind = .punctuation
            sign.subtype = Punctuation.subtract.rawValue
            unreadSourceToken(sign)
        }
        return true
    }
}
