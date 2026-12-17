// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`globaldefines`, `PC_AddGlobalDefine`, `PC_RemoveAllGlobalDefines`,
// `PC_AddGlobalDefinesToSource`, `LoadSourceFile`, `LoadSourceMemory`, `sourceFiles`, `PC_LoadSourceHandle`,
// `PC_FreeSourceHandle`, `PC_ReadTokenHandle`, `PC_SourceFileAndLine`, `PC_SetBaseFolder`,
// `PC_CheckOpenSourceHandles`), game/botlib.h (`pc_token_t`)

import Quake3Foundation

/// The bot library's precompiler: its global defines, the sources open by handle, and where files come from.
///
/// id had one of these, in globals, which the bot code, the game module and the client's modules all used. The port
/// gives the server's bot library one and the client one of its own, so that the client's menus never see the
/// game's defines or handles (`Reference/DIFFERENCES.md`).
///
/// The bot code loads a source with ``loadSource(_:)`` and reads it itself; the game's modules open one with
/// ``loadSourceHandle(_:)`` and read it a token at a time through ``readToken(handle:)``.
///
/// ```swift
/// var precompiler = Precompiler(environment: ScriptEnvironment(files: files))
/// let handle = precompiler.loadSourceHandle("ui/main.menu")
/// while let (isRead, token) = precompiler.readToken(handle: handle), isRead { parse(token) }
/// precompiler.freeSourceHandle(handle)
/// ```
public struct Precompiler: Sendable {
    /// The number of source handles, the first of which, 0, is never given (`MAX_SOURCEFILES`).
    public static let handleCount = 64

    /// Where files come from, with the base folder file names are below.
    public var environment: ScriptEnvironment

    /// The defines every new source starts with, the newest first (`globaldefines`).
    var globalDefines: [PrecompilerDefine] = []

    /// The sources open by handle, `nil` where a handle is free (`sourceFiles`).
    var sources = [PrecompilerSource?](repeating: nil, count: handleCount)

    /// The errors and warnings so far, oldest first.
    public internal(set) var messages: [ScriptMessage] = []

    /// Creates a precompiler with no global defines and no sources open.
    ///
    /// - Parameter environment: Where files come from.
    public init(environment: ScriptEnvironment) { self.environment = environment }

    /// Returns and removes the messages so far.
    ///
    /// - Returns: The messages, oldest first.
    public mutating func takeMessages() -> [ScriptMessage] {
        defer { messages = [] }
        return messages
    }

    /// Adds a define, written as after `#define`, that every source loaded from now on starts with
    /// (`PC_AddGlobalDefine`).
    ///
    /// Where two global defines have one name, a source finds the older first, as id's did.
    ///
    /// - Parameter text: The define's name and value, such as `MISSIONPACK`.
    /// - Returns: `true` if the define was made; otherwise, `false`, with its errors in ``messages``.
    @discardableResult
    public mutating func addGlobalDefine(_ text: String) -> Bool {
        let (define, defineMessages) = PrecompilerSource.define(from: text, environment: environment)
        messages += defineMessages
        guard let define else { return false }
        globalDefines.insert(define, at: 0)
        return true
    }

    /// Removes every global define (`PC_RemoveAllGlobalDefines`).
    public mutating func removeAllGlobalDefines() { globalDefines.removeAll() }

    /// Returns a source that reads a file below the base folder, with the global defines, or `nil` if there is no
    /// such file (`LoadSourceFile`).
    ///
    /// - Parameter name: The file's name below ``ScriptEnvironment/baseFolder``.
    /// - Returns: The source.
    public func loadSource(_ name: String) -> PrecompilerSource? {
        guard let script = environment.loadScript(name) else { return nil }
        return source(reading: script, name: name)
    }

    /// Returns a source that reads text in memory, with the global defines (`LoadSourceMemory`).
    ///
    /// - Parameters:
    ///   - memory: The text's bytes, read without compression.
    ///   - name: The name messages give it.
    /// - Returns: The source.
    public func loadSource(memory: [UInt8], name: String) -> PrecompilerSource {
        source(reading: ScriptLexer(memory: memory, name: name), name: name)
    }

    /// Returns a source that reads a script, with copies of the global defines (`PC_AddGlobalDefinesToSource`).
    ///
    /// - Parameters:
    ///   - script: The script.
    ///   - name: The source's name, at most 63 bytes as id's `MAX_QPATH` buffer kept it.
    /// - Returns: The source.
    private func source(reading script: ScriptLexer, name: String) -> PrecompilerSource {
        var source = PrecompilerSource(
            script: script, name: String(gameBytes: name.gameBytes.prefix(63)), environment: environment)
        for define in globalDefines { source.add(define) }
        return source
    }

    /// Opens a file below the game's folder and returns its handle, or 0 if there is no such file or no free
    /// handle (`PC_LoadSourceHandle`).
    ///
    /// As in id's code, this sets the base folder to the game's folder for later loads too.
    ///
    /// - Parameter name: The file's path.
    /// - Returns: A handle from 1 to 63, or 0.
    public mutating func loadSourceHandle(_ name: String) -> Int32 {
        guard let handle = sources.indices.dropFirst().first(where: { sources[$0] == nil }) else { return 0 }
        environment.baseFolder = ""
        guard let source = loadSource(name) else { return 0 }
        sources[handle] = source
        return Int32(handle)
    }

    /// Closes a source opened by handle (`PC_FreeSourceHandle`).
    ///
    /// - Parameter handle: The handle.
    /// - Returns: `true` if a source was open with the handle; otherwise, `false`.
    @discardableResult
    public mutating func freeSourceHandle(_ handle: Int32) -> Bool {
        guard let index = openIndex(handle) else { return false }
        sources[index] = nil
        return true
    }

    /// Reads the next token of a source opened by handle (`PC_ReadTokenHandle`).
    ///
    /// The token is given even when the read fails, as it stands after the failure, which is what id's modules
    /// saw.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: Whether a token was read, and the token; `nil` if no source is open with the handle.
    public mutating func readToken(handle: Int32) -> (isRead: Bool, token: PrecompilerToken)? {
        guard let index = openIndex(handle), var source = sources[index] else { return nil }
        var token = ScriptToken()
        let isRead = source.readToken(into: &token)
        messages += source.takeMessages()
        sources[index] = source
        return (isRead, PrecompilerToken(token))
    }

    /// Returns the name a source opened by handle was loaded by and the line its current script is on
    /// (`PC_SourceFileAndLine`).
    ///
    /// - Parameter handle: The handle.
    /// - Returns: The name and the line, or `nil` if no source is open with the handle.
    public func sourceFileAndLine(handle: Int32) -> (name: String, line: Int32)? {
        guard let index = openIndex(handle), let source = sources[index] else { return nil }
        return (source.name, source.line)
    }

    /// Records an error for each source still open by handle (`PC_CheckOpenSourceHandles`).
    public mutating func checkOpenSourceHandles() {
        for source in sources.compactMap(\.self) {
            messages.append(ScriptMessage(kind: .error, text: "file \(source.scriptName) still open in precompiler\n"))
        }
    }

    /// Returns the slot of a handle if a source is open with it; otherwise, `nil`.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: The slot.
    private func openIndex(_ handle: Int32) -> Int? {
        guard handle >= 1 && Int(handle) < Self.handleCount, sources[Int(handle)] != nil else { return nil }
        return Int(handle)
    }
}

/// A token as the bot library hands it to the game's modules (`pc_token_t`, `botlib.h`).
///
/// The values are narrowed to the module's `int` and `float`, and a string loses its quotes.
///
/// ```swift
/// if let (isRead, token) = precompiler.readToken(handle: handle), isRead, token.kind == .name { names.append(token.text) }
/// ```
public struct PrecompilerToken: Sendable, Equatable {
    /// The token's kind (`type`).
    public var kind: ScriptTokenKind

    /// The token's subtype, as ``ScriptToken/subtype`` (`subtype`).
    public var subtype: Int32

    /// The token's whole value as a module's `int` (`intvalue`).
    public var integerValue: Int32

    /// The token's floating-point value as a module's `float` (`floatvalue`).
    public var floatValue: Float

    /// The token's text, without the quotes of a string (`string`).
    public var text: String

    /// Creates the form of a token the modules get.
    ///
    /// - Parameter token: The token.
    public init(_ token: ScriptToken) {
        kind = token.kind
        subtype = token.subtype
        integerValue = Int32(bitPattern: token.integerValue)
        floatValue = Float(token.floatValue)
        text = token.kind == .string ? token.text.withoutDoubleQuotes : token.text
    }
}
