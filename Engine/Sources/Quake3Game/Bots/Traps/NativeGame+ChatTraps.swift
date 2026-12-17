// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the chat AI's `trap_Bot*` calls and `trap_UnifyWhiteSpaces`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Gives a bot a state in the chat AI (`trap_BotAllocChatState`).
    ///
    /// - Returns: The chat state, or `nil` when the library has none free.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func allocateBotChatState() throws(EngineError) -> BotChatStateHandle? {
        let handle = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.allocateChatState()
        }
        return handle.flatMap { BotChatStateHandle(rawValue: $0.rawValue) }
    }

    /// Frees a chat state (`trap_BotFreeChatState`).
    ///
    /// - Parameter chatState: The chat state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func freeBotChatState(_ chatState: BotChatStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.freeChatState(ChatStateHandle(rawValue: chatState?.rawValue ?? 0), world: world)
        }
    }

    /// Loads a chat file's named chat into a chat state, and returns the library's status (`trap_BotLoadChatFile`).
    ///
    /// - Parameters:
    ///   - chatState: The chat state.
    ///   - file: The chat file.
    ///   - name: The chat's name in the file.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func loadBotChatFile(_ chatState: BotChatStateHandle?, file: String, name: String) throws(EngineError)
        -> Int32
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.loadChatFile(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), file: file, name: name, world: world
            ).rawValue
        }
    }

    /// Sets the gender a chat state's chats use (`trap_BotSetChatGender`).
    ///
    /// - Parameters:
    ///   - chatState: The chat state.
    ///   - gender: The gender.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func setBotChatGender(_ chatState: BotChatStateHandle?, _ gender: BotChatGender) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.setChatGender(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0),
                ChatGender(rawValue: gender.rawValue) ?? .genderless, world: world)
        }
    }

    /// Sets the name and client a chat state chats as (`trap_BotSetChatName`).
    ///
    /// - Parameters:
    ///   - chatState: The chat state.
    ///   - name: The bot's name.
    ///   - client: The bot's client number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func setBotChatName(_ chatState: BotChatStateHandle?, _ name: String, client: Int) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.setChatName(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), name: name, client: Int32(client), world: world)
        }
    }

    /// Adds a message to a bot's console queue (`trap_BotQueueConsoleMessage`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - kind: What kind of message it is.
    ///   - text: The message.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func queueBotConsoleMessage(
        _ chatState: BotChatStateHandle?, kind: BotConsoleMessageKind, _ text: String
    ) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.queueConsoleMessage(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), type: kind.rawValue, text: text, world: world)
        }
    }

    /// Removes a message from a bot's console queue (`trap_BotRemoveConsoleMessage`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - handle: The message's handle.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func removeBotConsoleMessage(_ chatState: BotChatStateHandle?, handle: Int32) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.removeConsoleMessage(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), message: handle, world: world)
        }
    }

    /// Returns the oldest message in a bot's console queue (`trap_BotNextConsoleMessage`).
    ///
    /// - Parameter chatState: The bot's chat state.
    /// - Returns: The message, or `nil` when the queue is empty.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func nextBotConsoleMessage(_ chatState: BotChatStateHandle?) throws(EngineError) -> BotConsoleMessage? {
        let message = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.nextConsoleMessage(ChatStateHandle(rawValue: chatState?.rawValue ?? 0), world: world)
        }
        return message.map {
            BotConsoleMessage(
                handle: $0.handle, time: $0.time, kind: BotConsoleMessageKind(rawValue: $0.type) ?? .normal,
                text: $0.text)
        }
    }

    /// Returns the number of messages in a bot's console queue (`trap_BotNumConsoleMessages`).
    ///
    /// - Parameter chatState: The bot's chat state.
    /// - Returns: The number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botConsoleMessageCount(_ chatState: BotChatStateHandle?) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.consoleMessageCount(ChatStateHandle(rawValue: chatState?.rawValue ?? 0), world: world)
        }
    }

    /// Chooses a chat of a type and fills in its variables, ready to enter (`trap_BotInitialChat`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - type: The chat's type, such as `death_rail`.
    ///   - contexts: The synonym contexts, `CONTEXT_*` bits.
    ///   - variables: Up to eight texts for the chat's variables.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botInitialChat(
        _ chatState: BotChatStateHandle?, type: String, contexts: Int32, variables: [String]
    ) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.initialChat(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), kind: type, context: contexts,
                variables: variables, world: world)
        }
    }

    /// Returns the number of chats a chat state has of a type (`trap_BotNumInitialChats`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - type: The chat's type.
    /// - Returns: The number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botInitialChatCount(_ chatState: BotChatStateHandle?, type: String) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.initialChatCount(ChatStateHandle(rawValue: chatState?.rawValue ?? 0), kind: type, world: world)
        }
    }

    /// Chooses a reply to a message, ready to enter, and returns whether there was one (`trap_BotReplyChat`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - message: The message to reply to.
    ///   - matchContexts: The match contexts, `MTCONTEXT_*` bits.
    ///   - synonymContexts: The synonym contexts, `CONTEXT_*` bits.
    ///   - variables: Up to eight texts for the reply's variables.
    /// - Returns: `true` if the bot replies; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botReplyChat(
        _ chatState: BotChatStateHandle?, message: String, matchContexts: Int32, synonymContexts: Int32,
        variables: [String]
    ) throws(EngineError) -> Bool {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.replyChat(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), to: message, matchContext: matchContexts,
                variableContext: synonymContexts,
                variables: variables, world: world)
        }
    }

    /// Returns the length of the chat a chat state has ready (`trap_BotChatLength`).
    ///
    /// - Parameter chatState: The bot's chat state.
    /// - Returns: The length in bytes, 0 for none.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botChatLength(_ chatState: BotChatStateHandle?) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.chatLength(ChatStateHandle(rawValue: chatState?.rawValue ?? 0), world: world)
        }
    }

    /// Says the chat a chat state has ready (`trap_BotEnterChat`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - client: The player to tell, for ``BotChatDestination/tell``; otherwise the bot itself.
    ///   - destination: Whom to say it to.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func enterBotChat(_ chatState: BotChatStateHandle?, client: Int, to destination: BotChatDestination)
        throws(EngineError)
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.enterChat(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), client: Int32(client),
                destination: ChatDestination(rawValue: destination.rawValue) ?? .all,
                world: world)
        }
    }

    /// Returns the chat a chat state has ready, cut to a buffer, and clears it (`trap_BotGetChatMessage`).
    ///
    /// - Parameters:
    ///   - chatState: The bot's chat state.
    ///   - capacity: The size of id's buffer, with its zero byte.
    /// - Returns: The chat.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botChatMessage(_ chatState: BotChatStateHandle?, capacity: Int) throws(EngineError) -> String {
        let bytes = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.takeChatMessage(
                ChatStateHandle(rawValue: chatState?.rawValue ?? 0), capacity: capacity, world: world)
        }
        return Self.chatText(bytes ?? [])
    }

    /// Matches a message against the match templates (`trap_BotFindMatch`).
    ///
    /// - Parameters:
    ///   - text: The message.
    ///   - contexts: The match contexts to try, `MTCONTEXT_*` bits.
    /// - Returns: The match, or `nil` when no template matches.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func findBotMatch(_ text: String, contexts: UInt32) throws(EngineError) -> BotMessageMatch? {
        var match = ChatMatch()
        let found = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.findMatch(text, in: &match, context: Int32(bitPattern: contexts))
        }
        guard found else { return nil }
        return BotMessageMatch(
            text: Self.chatText(match.text), type: match.type, subtype: match.subtype,
            variables: match.variables.map { (Int32($0.offset), $0.length) })
    }

    /// Returns the text of one of a match's variables, cut to a buffer (`trap_BotMatchVariable`).
    ///
    /// - Parameters:
    ///   - match: The match.
    ///   - variable: The variable's index, from 0 to 7.
    ///   - capacity: The size of id's buffer, with its zero byte.
    /// - Returns: The text, empty for a variable the match hasn't.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botMatchVariable(_ match: BotMessageMatch, _ variable: Int, capacity: Int) throws(EngineError)
        -> String
    {
        var libraryMatch = ChatMatch()
        let text = match.text.gameBytes.prefix(ChatMatch.textCapacity - 1)
        libraryMatch.text.replaceSubrange(0..<text.count, with: text)
        libraryMatch.type = match.type
        libraryMatch.subtype = match.subtype
        libraryMatch.variables = match.variables.map {
            ChatMatch.Variable(offset: Int8(truncatingIfNeeded: $0.offset), length: $0.length)
        }
        return try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.matchVariable(libraryMatch, Int32(variable), capacity: capacity, world: world)
        }
    }

    /// Returns a text with its words replaced by their synonyms' main forms (`trap_BotReplaceSynonyms`).
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - contexts: The synonym contexts, `CONTEXT_*` bits.
    /// - Returns: The text with the synonyms replaced.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func replaceBotSynonyms(_ text: String, contexts: UInt32) throws(EngineError) -> String {
        var bytes = text.gameBytes + [0]
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.replaceSynonyms(in: &bytes, context: Int32(bitPattern: contexts))
        }
        return Self.chatText(bytes)
    }

    /// Returns a text with each run of white space made one space (`trap_UnifyWhiteSpaces`).
    ///
    /// - Parameter text: The text.
    /// - Returns: The unified text.
    /// - Throws: Nothing: the white space is unified without the library's state.
    mutating func unifyWhiteSpaces(_ text: String) throws(EngineError) -> String {
        var bytes = text.gameBytes + [0]
        BotLibrary.unifyWhiteSpaces(in: &bytes)
        return Self.chatText(bytes)
    }
}
