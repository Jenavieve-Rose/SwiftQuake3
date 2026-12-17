// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_ReadDefineParms`, `PC_StringizeTokens`, `PC_MergeTokens`,
// `PC_AddBuiltinDefines`, `PC_ExpandBuiltinDefine`, `PC_ExpandDefine`, `PC_ExpandDefineIntoSource`)

import Quake3Foundation

extension PrecompilerSource {
    /// The most parameters a define's arguments are read for (`MAX_DEFINEPARMS`).
    static let maximumParameters = 128

    /// Defines `__LINE__`, `__FILE__`, `__DATE__` and `__TIME__`, which can't be undefined (`PC_AddBuiltinDefines`).
    ///
    /// id's bot library never calls this; the port keeps it for completeness.
    public mutating func addBuiltinDefines() {
        for builtin in BuiltinDefine.allCases {
            var define = PrecompilerDefine(name: builtin.name)
            define.isFixed = true
            define.builtin = builtin
            add(define)
        }
    }

    /// Reads the arguments of a define with parameters: `(`, then tokens separated by commas, then `)`
    /// (`PC_ReadDefineParms`).
    ///
    /// id's counting stays: an inner `(` is dropped and counted, and the first `)` that brings the count to zero or
    /// below ends the list, so `F((a))` gives the argument `a` and leaves a `)` to read.
    ///
    /// - Parameter define: The define.
    /// - Returns: The tokens of each argument, empty for one not given; `nil` after an error.
    mutating func readArguments(of define: PrecompilerDefine) -> [[ScriptToken]]? {
        var token = ScriptToken()
        guard readSourceToken(into: &token) else {
            error("define \(define.name) missing parms")
            return nil
        }
        if define.parameters.count > Self.maximumParameters {
            error("define with more than \(Self.maximumParameters) parameters")
            return nil
        }
        var arguments = [[ScriptToken]](repeating: [], count: define.parameters.count)
        guard token.text == "(" else {
            unreadSourceToken(token)
            error("define \(define.name) missing parms")
            return nil
        }
        var count = 0
        var indent = 0
        var isDone = false
        while !isDone {
            if count >= Self.maximumParameters {
                error("define \(define.name) with too many parms")
                return nil
            }
            if count >= define.parameters.count {
                warning("define \(define.name) has too many parms")
                return nil
            }
            var isAfterComma = true
            while !isDone {
                guard readSourceToken(into: &token) else {
                    error("define \(define.name) incomplete")
                    return nil
                }
                if token.text == "," && indent <= 0 {
                    if isAfterComma { warning("too many comma's") }
                    break
                }
                isAfterComma = false
                if token.text == "(" {
                    indent += 1
                    continue
                } else if token.text == ")" {
                    indent -= 1
                    if indent <= 0 {
                        if arguments[define.parameters.count - 1].isEmpty { warning("too few define parms") }
                        isDone = true
                        break
                    }
                }
                arguments[count].append(token)
            }
            count += 1
        }
        return arguments
    }

    /// Returns the tokens a define stands for where its name was read, with its arguments put in, `#` parameters
    /// made strings and `##` joins made (`PC_ExpandDefine`).
    ///
    /// - Parameters:
    ///   - define: The define.
    ///   - nameToken: The token of the define's name.
    /// - Returns: The tokens, perhaps none; `nil` after an error.
    mutating func expand(_ define: PrecompilerDefine, at nameToken: ScriptToken) -> [ScriptToken]? {
        if let builtin = define.builtin { return [expand(builtin, at: nameToken)] }
        var arguments: [[ScriptToken]] = []
        if define.takesArguments {
            guard let read = readArguments(of: define) else { return nil }
            arguments = read
        }
        var tokens: [ScriptToken] = []
        var index = 0
        while index < define.tokens.count {
            let token = define.tokens[index]
            index += 1
            if token.kind == .name, let parameter = define.parameterIndex(of: token.text) {
                tokens += arguments[parameter]
            } else if token.text == "#" {
                guard index < define.tokens.count, let parameter = define.parameterIndex(of: define.tokens[index].text)
                else {
                    warning("stringizing operator without define parameter")
                    continue
                }
                index += 1
                tokens.append(Self.stringized(arguments[parameter]))
            } else {
                tokens.append(token)
            }
        }
        var position = 0
        while position < tokens.count {
            if position + 2 < tokens.count, tokens[position + 1].text.hasPrefix("##") {
                guard Self.merge(&tokens[position], with: tokens[position + 2]) else {
                    error("can't merge \(tokens[position].text) with \(tokens[position + 2].text)")
                    return nil
                }
                tokens.removeSubrange(position + 1...position + 2)
                continue
            }
            position += 1
        }
        return tokens
    }

    /// Returns the token a built-in define stands for where its name was read (`PC_ExpandBuiltinDefine`).
    ///
    /// The token is a copy of the name's, with new text, kind and subtype.
    ///
    /// - Parameters:
    ///   - builtin: The built-in value.
    ///   - nameToken: The token of the name.
    /// - Returns: The token.
    func expand(_ builtin: BuiltinDefine, at nameToken: ScriptToken) -> ScriptToken {
        var token = nameToken
        switch builtin {
        case .line:
            token.text = "\(nameToken.line)"
            token.integerValue = UInt32(bitPattern: nameToken.line)
            token.floatValue = Double(nameToken.line)
            token.kind = .number
            token.subtype = NumberFlags([.decimal, .integer]).rawValue
            return token
        case .file:
            token.text = scriptName
        case .date:
            let clock = environment.clockText.gameBytes
            token.text = "\"" + String(gameBytes: clock[4..<11] + clock[20..<24]) + "\""
        case .time:
            let clock = environment.clockText.gameBytes
            token.text = "\"" + String(gameBytes: clock[11..<19]) + "\""
        }
        token.kind = .name
        token.subtype = Int32(token.text.gameBytes.count)
        return token
    }

    /// Expands a define and makes its tokens the next ones read (`PC_ExpandDefineIntoSource`).
    ///
    /// - Parameters:
    ///   - define: The define.
    ///   - nameToken: The token of the define's name.
    /// - Returns: `true` if the define gave tokens; `false` if it gave none, or after an error.
    mutating func expandIntoSource(_ define: PrecompilerDefine, at nameToken: ScriptToken) -> Bool {
        guard let tokens = expand(define, at: nameToken), !tokens.isEmpty else { return false }
        unreadSourceTokens(tokens)
        return true
    }

    /// Returns an argument's tokens as one string, their texts joined without spaces (`PC_StringizeTokens`).
    ///
    /// The other values of the string are zero, where id left them as the stack had them.
    ///
    /// - Parameter tokens: The argument's tokens.
    /// - Returns: The string token, quotes included, at most 1,023 bytes.
    static func stringized(_ tokens: [ScriptToken]) -> ScriptToken {
        var token = ScriptToken()
        token.kind = .string
        var text: [UInt8] = [UInt8(ascii: "\"")]
        for part in tokens { text += part.text.gameBytes }
        text.append(UInt8(ascii: "\""))
        token.text = String(gameBytes: text.prefix(ScriptToken.maximumLength - 1))
        return token
    }

    /// Joins a token with the one after a `##` (`PC_MergeTokens`).
    ///
    /// A name joins a name or number, and a string a string; the first token keeps its kind and subtype.
    ///
    /// - Parameters:
    ///   - first: The token before the `##`, which becomes the joined token.
    ///   - second: The token after it.
    /// - Returns: `true` if the two could be joined; otherwise, `false`.
    static func merge(_ first: inout ScriptToken, with second: ScriptToken) -> Bool {
        if first.kind == .name && (second.kind == .name || second.kind == .number) {
            first.text += second.text
            return true
        }
        if first.kind == .string && second.kind == .string {
            first.text = String(gameBytes: first.text.gameBytes.dropLast() + second.text.gameBytes.dropFirst())
            return true
        }
        return false
    }
}
