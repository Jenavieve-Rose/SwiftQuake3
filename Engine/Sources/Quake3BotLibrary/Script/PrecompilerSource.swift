// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`source_t`, `indent_t`, `SourceError`, `SourceWarning`, `PC_PushIndent`,
// `PC_PopIndent`, `PC_PushScript`, `PC_ReadSourceToken`, `PC_UnreadSourceToken`, `PC_ReadLine`, `PC_ReadToken`)

import Foundation
import Quake3Foundation

/// A script read through the bot library's precompiler: C's `#` directives and macros on top of the tokens of
/// ``ScriptLexer`` (`source_t`, `l_precomp.c`).
///
/// ``Precompiler/loadSource(_:)`` makes one for a file, with the precompiler's global defines. Reading it gives the
/// tokens left after `#if`, `#ifdef` and their kin, `#define`, `#include`, `#eval` and `$evalint`, with macros
/// expanded. A source keeps a stack of scripts, the file and those it includes, tokens to read again ahead of them,
/// its defines, and the conditions it is inside.
///
/// The quirks of id's precompiler stay, because the game's files were written against them: a string read while a
/// condition skips text still joins the next string, which can end the skipping first; a define with an empty value
/// ends the read; nested parentheses in a macro's arguments end the list early.
///
/// Errors and warnings go to ``messages``, in order, with the file and line of the script being read.
///
/// ```swift
/// guard var source = precompiler.loadSource("botfiles/items.c") else { return }
/// var token = ScriptToken()
/// while source.readToken(into: &token) { handle(token) }
/// ```
public struct PrecompilerSource: Sendable {
    /// A condition the source is inside (`indent_t`).
    struct Indent: Sendable {
        /// The directive that opened it.
        var kind: IndentKind

        /// A Boolean value that indicates whether the text inside is skipped.
        var skips: Bool

        /// The serial number of the script it was opened in.
        var script: Int
    }

    /// The directive that opened a condition (`INDENT_*`, `l_precomp.h`).
    enum IndentKind: Int32, Sendable {
        /// `#if` (`INDENT_IF`).
        case `if` = 0x0001

        /// `#else` (`INDENT_ELSE`).
        case `else` = 0x0002

        /// `#elif` (`INDENT_ELIF`).
        case elif = 0x0004

        /// `#ifdef` (`INDENT_IFDEF`).
        case ifdef = 0x0008

        /// `#ifndef` (`INDENT_IFNDEF`).
        case ifndef = 0x0010
    }

    /// A script on the source's stack, with a number that tells it from every other script the source has read.
    struct StackedScript: Sendable {
        /// The script's reader.
        var lexer: ScriptLexer

        /// The script's serial number in the source, which conditions record.
        let serial: Int
    }

    /// The name the source was loaded by (`filename`).
    public let name: String

    /// The folder `#include` tries after the base folder (`includepath`): empty, as the bot library never sets it.
    public var includePath = ""

    /// Where included files come from.
    var environment: ScriptEnvironment

    /// The scripts being read, the file last included at the end (`scriptstack`).
    var scripts: [StackedScript]

    /// The serial number the next script pushed gets.
    var nextSerial = 1

    /// The tokens to read before the scripts, the next one at the end (`tokens`).
    var pending: [ScriptToken] = []

    /// The defines by name, the one found first at the end of each list (`definehash`).
    var defines: [String: [PrecompilerDefine]] = [:]

    /// The conditions the source is inside, the innermost at the end (`indentstack`).
    var indents: [Indent] = []

    /// The number of enclosing conditions that skip text (`skip`).
    var skip = 0

    /// The last token ``readToken(into:)`` gave (`token`).
    public internal(set) var lastToken = ScriptToken()

    /// The errors and warnings so far, oldest first.
    public internal(set) var messages: [ScriptMessage] = []

    /// Creates a source that reads a script, with no defines.
    ///
    /// - Parameters:
    ///   - script: The script, which becomes the bottom of the stack.
    ///   - name: The name the source was loaded by.
    ///   - environment: Where included files come from.
    public init(script: ScriptLexer, name: String, environment: ScriptEnvironment) {
        self.name = name
        self.environment = environment
        scripts = [StackedScript(lexer: script, serial: 0)]
    }

    /// The name of the script being read, which messages give.
    public var scriptName: String { scripts[scripts.count - 1].lexer.name }

    /// The line the script being read is on (`scriptstack->line`).
    public var line: Int32 { scripts[scripts.count - 1].lexer.line }

    /// Returns and removes the messages so far.
    ///
    /// - Returns: The messages, oldest first.
    public mutating func takeMessages() -> [ScriptMessage] {
        defer { messages = [] }
        return messages
    }

    /// Records an error with the script's name and line (`SourceError`).
    ///
    /// - Parameter text: The error.
    public mutating func error(_ text: String) {
        messages.append(ScriptMessage(kind: .error, text: "file \(scriptName), line \(line): \(text)\n"))
    }

    /// Records a warning with the script's name and line (`SourceWarning`).
    ///
    /// - Parameter text: The warning.
    public mutating func warning(_ text: String) {
        messages.append(ScriptMessage(kind: .warning, text: "file \(scriptName), line \(line): \(text)\n"))
    }

    /// Opens a condition (`PC_PushIndent`).
    ///
    /// - Parameters:
    ///   - kind: The directive that opens it.
    ///   - skips: Whether the text inside is skipped.
    mutating func pushIndent(_ kind: IndentKind, skips: Bool) {
        indents.append(Indent(kind: kind, skips: skips, script: scripts[scripts.count - 1].serial))
        if skips { skip += 1 }
    }

    /// Closes the innermost condition if the script being read opened it (`PC_PopIndent`).
    ///
    /// - Returns: The closed condition's directive and whether it skipped, or `nil` and `false` if none was closed.
    mutating func popIndent() -> (kind: IndentKind?, skips: Bool) {
        guard let indent = indents.last, indent.script == scripts[scripts.count - 1].serial else { return (nil, false) }
        indents.removeLast()
        if indent.skips { skip -= 1 }
        return (indent.kind, indent.skips)
    }

    /// Puts an included script on top of the stack, unless one of the same name is already on it (`PC_PushScript`).
    ///
    /// - Parameter script: The script.
    mutating func push(_ script: ScriptLexer) {
        if scripts.contains(where: { $0.lexer.name.compareIgnoringCase(script.name) == .orderedSame }) {
            error("\(script.name) recursively included")
            return
        }
        scripts.append(StackedScript(lexer: script, serial: nextSerial))
        nextSerial += 1
    }

    /// Reads the next token without directives or macros: a token waiting to be read again, or the next from the
    /// scripts, leaving each included script at its end (`PC_ReadSourceToken`).
    ///
    /// - Parameter token: Where the token goes.
    /// - Returns: `true` if a token was read; `false` at the end of the first script or after its error.
    mutating func readSourceToken(into token: inout ScriptToken) -> Bool {
        while pending.isEmpty {
            let top = scripts.count - 1
            let isRead = scripts[top].lexer.readToken(into: &token)
            messages += scripts[top].lexer.takeMessages()
            if isRead { return true }
            if scripts[top].lexer.isAtEnd {
                while let indent = indents.last, indent.script == scripts[top].serial {
                    warning("missing #endif")
                    _ = popIndent()
                }
            }
            if scripts.count == 1 { return false }
            scripts.removeLast()
        }
        token = pending.removeLast()
        return true
    }

    /// Makes a token the next one read (`PC_UnreadSourceToken`).
    ///
    /// - Parameter token: The token.
    mutating func unreadSourceToken(_ token: ScriptToken) { pending.append(token) }

    /// Makes tokens the next ones read, in their order.
    ///
    /// - Parameter tokens: The tokens.
    mutating func unreadSourceTokens(_ tokens: [ScriptToken]) { pending += tokens.reversed() }

    /// Reads a token of the line being read, or of the next after a backslash (`PC_ReadLine`).
    ///
    /// A token on a later line is put back.
    ///
    /// - Parameter token: Where the token goes.
    /// - Returns: `true` if a token of the line was read; otherwise, `false`.
    mutating func readLine(into token: inout ScriptToken) -> Bool {
        var crossLine: Int32 = 0
        repeat {
            guard readSourceToken(into: &token) else { return false }
            if token.linesCrossed > crossLine {
                unreadSourceToken(token)
                return false
            }
            crossLine = 1
        } while token.text == "\\"
        return true
    }

    /// Returns the define found first for a name, or `nil` (`PC_FindHashedDefine`).
    ///
    /// - Parameter name: The name, compared case-sensitively.
    /// - Returns: The define.
    func define(named name: String) -> PrecompilerDefine? { defines[name]?.last }

    /// Adds a define, found before others of its name (`PC_AddDefineToHash`).
    ///
    /// - Parameter define: The define.
    mutating func add(_ define: PrecompilerDefine) { defines[define.name, default: []].append(define) }

    /// Reads the next token after directives and macros (`PC_ReadToken`).
    ///
    /// A string joins the next token if it is a string too, read the same way. On a failure `token` keeps what was
    /// read last, as id's did.
    ///
    /// ```swift
    /// var token = ScriptToken()
    /// while source.readToken(into: &token), token.kind == .name { names.append(token.text) }
    /// ```
    ///
    /// - Parameter token: Where the token goes.
    /// - Returns: `true` if a token was read; `false` at the end, or after an error.
    @discardableResult
    public mutating func readToken(into token: inout ScriptToken) -> Bool {
        while true {
            guard readSourceToken(into: &token) else { return false }
            if token.kind == .punctuation && token.text.hasPrefix("#") {
                guard readDirective() else { return false }
                continue
            }
            if token.kind == .punctuation && token.text.hasPrefix("$") {
                guard readDollarDirective() else { return false }
                continue
            }
            if token.kind == .string {
                var next = ScriptToken()
                if readToken(into: &next) {
                    if next.kind == .string {
                        var text = token.text.gameBytes.dropLast()
                        let added = next.text.gameBytes.dropFirst()
                        if text.count + added.count + 1 >= ScriptToken.maximumLength {
                            token.text = String(gameBytes: text)
                            error("string longer than MAX_TOKEN \(ScriptToken.maximumLength)\n")
                            return false
                        }
                        text += added
                        token.text = String(gameBytes: text)
                    } else {
                        unreadSourceToken(next)
                    }
                }
            }
            if skip > 0 { continue }
            if token.kind == .name, let define = define(named: token.text) {
                guard expandIntoSource(define, at: token) else { return false }
                continue
            }
            lastToken = token
            return true
        }
    }

    /// Makes the last token read come again (`PC_UnreadLastToken`).
    public mutating func unreadLastToken() { unreadSourceToken(lastToken) }

    /// Makes a token the next one read (`PC_UnreadToken`).
    ///
    /// - Parameter token: The token.
    public mutating func unread(_ token: ScriptToken) { unreadSourceToken(token) }
}
