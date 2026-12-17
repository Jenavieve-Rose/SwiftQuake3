// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotAllocChatState`, `BotFreeChatState`, `BotQueueConsoleMessage`,
// `BotRemoveConsoleMessage`, `BotNextConsoleMessage`, `BotNumConsoleMessages`, `BotNumInitialChats`,
// `BotInitialChat`, `BotReplyChat`, `BotChatLength`, `BotEnterChat`, `BotGetChatMessage`, `BotSetChatGender`,
// `BotSetChatName`)

import Quake3Foundation

extension BotLibrary {
    /// Makes a chat state for a bot and returns its handle, or `nil` when all 64 are in use (`BotAllocChatState`).
    ///
    /// ```swift
    /// guard let chat = library.allocateChatState() else { return }
    /// ```
    ///
    /// - Returns: The handle, from 1 to 64.
    public mutating func allocateChatState() -> ChatStateHandle? {
        guard let index = (1...BotChatSystem.stateCount).first(where: { chat.states[$0] == nil }) else { return nil }
        chat.states[index] = BotChatState()
        return ChatStateHandle(rawValue: Int32(index))
    }

    /// Frees a chat state and its console messages, and its chat while `bot_reloadcharacters` is set
    /// (`BotFreeChatState`).
    ///
    /// - Parameters:
    ///   - handle: The state.
    ///   - world: Where a bad handle is reported.
    public mutating func freeChatState(_ handle: ChatStateHandle, world: some BotLibraryImport) {
        guard let index = chat.stateIndex(handle, world: world) else { return }
        if variables.value(of: "bot_reloadcharacters") != 0 { chat.freeChat(ofState: index) }
        while let first = chat.states[index]?.consoleMessages.first {
            chat.removeMessage(at: index, handle: first.handle)
        }
        chat.states[index] = nil
    }

    /// Queues a message a bot sees on its console, stamped with ``areaTime`` (`BotQueueConsoleMessage`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - type: The message's kind, which the game chooses.
    ///   - text: The message, of which 256 bytes at most are kept.
    ///   - world: Where a bad handle or a full queue is reported.
    public mutating func queueConsoleMessage(
        _ handle: ChatStateHandle, type: Int32, text: String, world: some BotLibraryImport
    ) {
        guard let index = chat.stateIndex(handle, world: world) else { return }
        if !chat.queue(at: index, type: type, text: text.gameBytes, time: areaTime) {
            world.print(.error, "empty console message heap\n")
        }
    }

    /// Removes a bot's console message (`BotRemoveConsoleMessage`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - message: The message's handle; one the state doesn't hold is ignored.
    ///   - world: Where a bad handle is reported.
    public mutating func removeConsoleMessage(_ handle: ChatStateHandle, message: Int32, world: some BotLibraryImport) {
        guard let index = chat.stateIndex(handle, world: world) else { return }
        chat.removeMessage(at: index, handle: message)
    }

    /// Returns a bot's oldest console message, or `nil` when it has none (`BotNextConsoleMessage`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - world: Where a bad handle is reported.
    /// - Returns: The message, which stays queued.
    public func nextConsoleMessage(_ handle: ChatStateHandle, world: some BotLibraryImport) -> BotConsoleMessage? {
        guard let index = chat.stateIndex(handle, world: world) else { return nil }
        return chat.states[index]?.consoleMessages.first
    }

    /// Returns the number of a bot's console messages (`BotNumConsoleMessages`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - world: Where a bad handle is reported.
    /// - Returns: The number, 0 for a bad handle.
    public func consoleMessageCount(_ handle: ChatStateHandle, world: some BotLibraryImport) -> Int32 {
        guard let index = chat.stateIndex(handle, world: world) else { return 0 }
        return Int32(chat.states[index]?.consoleMessages.count ?? 0)
    }

    /// Returns the number of lines of a kind in a bot's chat, printing it while `bot_testichat` is set
    /// (`BotNumInitialChats`).
    ///
    /// id's code reads the chat without checking there is one; the port gives 0 for a state with no chat file
    /// loaded (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - kind: The kind's name, compared without case.
    ///   - world: Where a bad handle and the test's lines are printed.
    /// - Returns: The number of lines.
    public func initialChatCount(_ handle: ChatStateHandle, kind: String, world: some BotLibraryImport) -> Int32 {
        guard let index = chat.stateIndex(handle, world: world), let chatIndex = chat.states[index]?.chat,
            let loaded = chat.chats[chatIndex], let kindIndex = loaded.kindIndex(named: kind)
        else { return 0 }
        let count = Int32(loaded.kinds[kindIndex].lines.count)
        if variables.value(of: "bot_testichat") != 0 {
            world.print(.message, "\(kind) has \(count) chat lines\n")
            world.print(.message, "-------------------\n")
        }
        return count
    }

    /// Builds a line of a kind from a bot's chat, with up to eight texts for its variables, ready to be said
    /// (`BotInitialChat`).
    ///
    /// ```swift
    /// library.initialChat(chat, kind: "game_enter", context: 0, variables: ["Sarge"], world: world)
    /// library.enterChat(chat, client: 0, destination: .all, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - kind: The kind's name, compared without case.
    ///   - context: The contexts whose synonyms are chosen by weight in the line.
    ///   - variables: The texts of variables 0 to 7 in order, `nil` for one not given.
    ///   - world: Where mistakes are reported.
    public mutating func initialChat(
        _ handle: ChatStateHandle, kind: String, context: Int32, variables: [String?], world: some BotLibraryImport
    ) {
        guard let index = chat.stateIndex(handle, world: world), chat.states[index]?.chat != nil,
            let line = chat.chooseLine(of: kind, forState: index, time: areaTime, random: &random)
        else { return }
        var match = ChatMatch()
        var start = 0
        for (variable, value) in variables.prefix(ChatMatchReader.variableCount).enumerated() {
            if let value { match.append(value.gameBytes, as: variable, at: &start) }
        }
        let inputs = ChatLineInputs(
            matchContext: UInt32(bitPattern: context), match: match, variableContext: 0, isReply: false)
        chat.construct(line, intoState: index, inputs: inputs, random: &random, world: world)
    }

    /// Builds a bot's reply to a message from the reply chats whose keys fit it best, ready to be said
    /// (`BotReplyChat`).
    ///
    /// The variables are added after the message's text, so a reply line's variables 0 to 7 can be the match's
    /// or these. While `bot_testrchat` is set, every line of the chosen reply is built and printed instead.
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - message: The message replied to.
    ///   - matchContext: The contexts whose synonyms are chosen by weight in the line.
    ///   - variableContext: The contexts whose synonyms are read in the variables.
    ///   - values: The texts of variables 0 to 7 in order, `nil` for one not given.
    ///   - world: Where mistakes are reported.
    /// - Returns: `true` if a reply was found; otherwise, `false`.
    @discardableResult
    public mutating func replyChat(
        _ handle: ChatStateHandle, to message: String, matchContext: Int32, variableContext: Int32,
        variables values: [String?], world: some BotLibraryImport
    ) -> Bool {
        guard let index = chat.stateIndex(handle, world: world), let state = chat.states[index],
            var chosen = chat.chooseReply(to: message.gameBytes, state: state, time: areaTime, random: &random)
        else { return false }
        var start = ChatText.length(chosen.match.text)
        for (variable, value) in values.prefix(ChatMatchReader.variableCount).enumerated() {
            if let value { chosen.match.append(value.gameBytes, as: variable, at: &start) }
        }
        let inputs = ChatLineInputs(
            matchContext: UInt32(bitPattern: matchContext), match: chosen.match,
            variableContext: UInt32(bitPattern: variableContext), isReply: true)
        if variables.value(of: "bot_testrchat") != 0 {
            for line in chat.replyChats[chosen.reply].lines {
                chat.construct(line.text, intoState: index, inputs: inputs, random: &random, world: world)
                chat.removeTildes(ofState: index)
                world.print(.message, "\(chat.messageText(ofState: index))\n")
            }
        } else {
            chat.replyChats[chosen.reply].lines[chosen.line].time = areaTime + ChatLine.recentTime
            let line = chat.replyChats[chosen.reply].lines[chosen.line].text
            chat.construct(line, intoState: index, inputs: inputs, random: &random, world: world)
        }
        return true
    }
}
