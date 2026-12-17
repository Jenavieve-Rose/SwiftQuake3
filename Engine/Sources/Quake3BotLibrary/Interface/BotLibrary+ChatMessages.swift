// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotChatLength`, `BotEnterChat`, `BotGetChatMessage`, `BotSetChatGender`,
// `BotSetChatName`, `BotFindMatch`, `BotMatchVariable`, `UnifyWhiteSpaces`, `StringContains`,
// `BotReplaceSynonyms`)

import Quake3Foundation

extension BotLibrary {
    /// Returns the length in bytes of a bot's line ready to be said (`BotChatLength`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - world: Where a bad handle is reported.
    /// - Returns: The length, 0 for none or a bad handle.
    public func chatLength(_ handle: ChatStateHandle, world: some BotLibraryImport) -> Int32 {
        guard let index = chat.stateIndex(handle, world: world) else { return 0 }
        return Int32(chat.messageText(ofState: index).unicodeScalars.count)
    }

    /// Says a bot's line, without its tildes, and empties it (`BotEnterChat`).
    ///
    /// The line goes as the bot's client command `say`, `say_team` or `tell <client>`; while `bot_testichat` is set
    /// it is printed instead. An empty line does nothing.
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - client: The client told, for ``ChatDestination/tell``.
    ///   - destination: Who the line goes to.
    ///   - world: Where the command runs and a bad handle is reported.
    public mutating func enterChat(
        _ handle: ChatStateHandle, client: Int32, destination: ChatDestination, world: some BotLibraryImport
    ) {
        guard let index = chat.stateIndex(handle, world: world), let state = chat.states[index],
            state.message[0] != 0
        else { return }
        chat.removeTildes(ofState: index)
        let text = chat.messageText(ofState: index)
        if variables.value(of: "bot_testichat") != 0 {
            world.print(.message, "\(text)\n")
        } else {
            let command =
                switch destination {
                case .team: "say_team \(text)"
                case .tell: "tell \(client) \(text)"
                case .all: "say \(text)"
                }
            actions.command(client: state.client, command, in: world)
        }
        chat.states[index]?.message[0] = 0
    }

    /// Returns the bytes `BotGetChatMessage` writes for a bot's line into a buffer of `capacity` bytes, and empties
    /// the line; returns `nil`, writing nothing, for a bad handle.
    ///
    /// The line loses its tildes. The buffer gets at most `capacity - 1` of its bytes and zeros to its end.
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - capacity: The buffer's size in bytes, at least 1.
    ///   - world: Where a bad handle is reported.
    /// - Returns: The buffer's bytes.
    public mutating func takeChatMessage(
        _ handle: ChatStateHandle, capacity: Int, world: some BotLibraryImport
    ) -> [UInt8]? {
        guard let index = chat.stateIndex(handle, world: world) else { return nil }
        return chat.takeMessage(ofState: index, capacity: capacity)
    }

    /// Returns a bot's line, without its tildes, and empties it (`BotGetChatMessage`).
    ///
    /// ```swift
    /// let line = library.takeChatMessage(chat, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - world: Where a bad handle is reported.
    /// - Returns: The line, empty for a bad handle.
    public mutating func takeChatMessage(_ handle: ChatStateHandle, world: some BotLibraryImport) -> String {
        String(
            gameBytes: ChatText.string(takeChatMessage(handle, capacity: ChatLineReader.capacity, world: world) ?? []))
    }

    /// Sets a bot's gender for reply chats (`BotSetChatGender`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - gender: The gender.
    ///   - world: Where a bad handle is reported.
    public mutating func setChatGender(_ handle: ChatStateHandle, _ gender: ChatGender, world: some BotLibraryImport) {
        guard let index = chat.stateIndex(handle, world: world) else { return }
        chat.states[index]?.gender = gender
    }

    /// Sets a bot's name, at most 31 bytes, and the client its lines are said as (`BotSetChatName`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - name: The name, which reply chats look for.
    ///   - client: The bot's client number.
    ///   - world: Where a bad handle is reported.
    public mutating func setChatName(
        _ handle: ChatStateHandle, name: String, client: Int32, world: some BotLibraryImport
    ) {
        guard let index = chat.stateIndex(handle, world: world) else { return }
        chat.states[index]?.client = client
        chat.states[index]?.name = Array(name.gameBytes.prefix(31))
    }

    /// Returns `true` if a message fits one of the match templates of the contexts, filling `match`; otherwise,
    /// `false` (`BotFindMatch`).
    ///
    /// ```swift
    /// var match = ChatMatch()
    /// if library.findMatch(text, in: &match, context: 1) { handle(match.type) }
    /// ```
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - match: The match, whose text and variables' offsets are set; the variables' lengths are left for those
    ///     the template doesn't reach.
    ///   - context: The contexts to try, a bit for each (`MTCONTEXT_*`).
    /// - Returns: Whether a template fits.
    public func findMatch(_ message: String, in match: inout ChatMatch, context: Int32) -> Bool {
        match.find(message.gameBytes, in: chat.templates, context: UInt32(bitPattern: context))
    }

    /// Returns the bytes `BotMatchVariable` writes for a match's variable into a buffer of `capacity` bytes.
    ///
    /// - Parameters:
    ///   - match: The match.
    ///   - variable: The variable, from 0 to 7; another is reported and gives an empty text.
    ///   - capacity: The buffer's size in bytes.
    ///   - world: Where a bad variable is reported.
    /// - Returns: The buffer's bytes from its start: the text, zeros as `strncpy` pads, and the closing zero.
    public func matchVariableBytes(
        _ match: ChatMatch, _ variable: Int32, capacity: Int, world: some BotLibraryImport
    ) -> [UInt8] {
        guard variable >= 0 && variable < Int32(ChatMatchReader.variableCount) else {
            world.print(.fatal, "BotMatchVariable: variable out of range\n")
            return [0]
        }
        return match.variableBytes(Int(variable), capacity: capacity)
    }

    /// Returns the text of a match's variable, at most `capacity - 1` bytes (`BotMatchVariable`).
    ///
    /// - Parameters:
    ///   - match: The match.
    ///   - variable: The variable, from 0 to 7.
    ///   - capacity: The size of id's buffer in bytes.
    ///   - world: Where a bad variable is reported.
    /// - Returns: The text.
    public func matchVariable(_ match: ChatMatch, _ variable: Int32, capacity: Int, world: some BotLibraryImport)
        -> String
    {
        String(gameBytes: ChatText.string(matchVariableBytes(match, variable, capacity: capacity, world: world)))
    }

    /// Makes each run of white space one space, and removes it at the start and the end (`UnifyWhiteSpaces`).
    ///
    /// The buffer keeps id's bytes after the text's new zero byte, which the bytecode's memory gets back whole.
    ///
    /// - Parameter buffer: The text and the bytes after its zero byte, changed in place.
    public static func unifyWhiteSpaces(in buffer: inout [UInt8]) { ChatText.unifyWhiteSpaces(&buffer) }

    /// Returns where a text first holds another, or -1 (`StringContains`).
    ///
    /// - Parameters:
    ///   - text: The text searched.
    ///   - part: The text looked for.
    ///   - caseSensitive: Whether case counts.
    /// - Returns: The index, or -1.
    public static func stringContains(_ text: String, _ part: String, caseSensitive: Bool) -> Int32 {
        Int32(ChatText.contains(text.gameBytes, part.gameBytes, caseSensitive: caseSensitive))
    }

    /// Replaces the synonyms of the contexts in a text with each list's first word (`BotReplaceSynonyms`).
    ///
    /// The buffer grows when a replacement is longer, as id's text grew in place.
    ///
    /// - Parameters:
    ///   - buffer: The text and the bytes after its zero byte, changed in place.
    ///   - context: The contexts, a bit for each (`CONTEXT_*`).
    public func replaceSynonyms(in buffer: inout [UInt8], context: Int32) {
        chat.synonyms.replace(in: &buffer, context: UInt32(bitPattern: context))
    }
}
