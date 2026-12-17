// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotCheckConsoleMessages`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// The match context of chat a bot may reply to (`MTCONTEXT_REPLYCHAT`, `match.h`).
    private static let replyChatContext: UInt32 = 128

    /// The synonym context of replies (`CONTEXT_REPLY`, `syn.h`).
    private static let replyContext: Int32 = 16

    /// The match subtype of team chat (`ST_TEAM`, `match.h`).
    private static let teamChatSubtype: Int32 = 32768

    /// The match variable holding the speaker's name (`NETNAME`, `match.h`).
    private static let nameVariable = 0

    /// The match variable holding the message (`MESSAGE`, `match.h`).
    private static let messageVariable = 2

    /// The size of id's chat message buffers, terminating zero included (`MAX_MESSAGE_SIZE`, `be_ai_chat.h`).
    private static let messageCapacity = 256

    /// Reads the messages in a bot's console queue: orders and team messages, and chat it may reply to
    /// (`BotCheckConsoleMessages`).
    ///
    /// A chat message waits one to two seconds to be read, unless ten or more messages are queued. Each message
    /// has its white space unified and its synonyms replaced, from the chat text on for a chat line, before the
    /// team commands (``matchBotMessage(_:message:)``) look at it. Chat no command took gets an Eliza-style
    /// reply now and then, when the bot isn't standing, is at a valid chat position and team play is off; with
    /// `bot_testrchat` on, every reply is printed instead.
    ///
    /// - Parameter client: The bot's slot in ``BotAIState/states``.
    /// - Throws: `EngineError` when the engine, the bot library or a later AI node fails.
    mutating func checkConsoleMessages(_ client: Int) throws(EngineError) {
        let number = bots.states[client].client
        let botName = try clientName(number, capacity: Self.netNameCapacity)
        let chatState = bots.states[client].chatState
        while let console = try nextBotConsoleMessage(chatState) {
            // A flooded queue is read quickly; otherwise a chat message takes some time to read.
            if try botConsoleMessageCount(chatState) < 10, console.kind == .chat,
                console.time > bots.floatTime - (1 + random.fraction())
            {
                break
            }
            var message = console.text
            // In a chat line, the white space and synonyms of the speaker's name stay.
            var start = 0
            if console.kind == .chat, let match = try findBotMatch(message, contexts: Self.replyChatContext) {
                start = max(0, Int(match.variables[Self.messageVariable].offset))
            }
            let unified = try unifyWhiteSpaces(Self.tail(of: message, from: start))
            message = Self.replacingTail(of: message, from: start, with: unified)
            let context = try synonymContext(client)
            let replaced = try replaceBotSynonyms(Self.tail(of: message, from: start), contexts: context)
            message = Self.replacingTail(of: message, from: start, with: replaced)
            if try !matchBotMessage(client, message: message), console.kind == .chat,
                bots.variables.noChat.integer == 0
            {
                switch try replyToChat(client, message: message, botName: botName, context: context) {
                case .removed:
                    try removeBotConsoleMessage(chatState, handle: console.handle)
                    continue
                case .replied:
                    try removeBotConsoleMessage(chatState, handle: console.handle)
                    bots.states[client].timers.stand = bots.floatTime + (try chatTime(client))
                    try enter(.stand, of: client, reason: "BotCheckConsoleMessages: reply chat")
                    return
                case .kept:
                    break
                }
            }
            try removeBotConsoleMessage(chatState, handle: console.handle)
        }
    }

    /// What became of a chat line a bot looked at for a reply.
    private enum ChatReplyOutcome {
        /// The line gets no reply and is removed straight away.
        case removed

        /// The bot replied: the line is removed, and the bot stands for the time it takes to type the reply.
        case replied

        /// The bot didn't reply; the line is removed with the others.
        case kept
    }

    /// Chooses whether a bot replies to a chat line no command took, and replies, as the reply part of
    /// `BotCheckConsoleMessages` does.
    ///
    /// Team chat and the bot's own lines get no reply. Otherwise a bot that may chat replies with a chance of
    /// 1.5 in one more than the number of bots, times its reply characteristic.
    ///
    /// - Parameters:
    ///   - client: The bot's slot in ``BotAIState/states``.
    ///   - message: The console message after unifying and synonyms.
    ///   - botName: The bot's name.
    ///   - context: The bot's synonym contexts.
    /// - Returns: What the caller does with the line.
    /// - Throws: `EngineError` when the engine or the bot library fails.
    private mutating func replyToChat(
        _ client: Int, message: String, botName: String, context: UInt32
    ) throws(EngineError) -> ChatReplyOutcome {
        let chatState = bots.states[client].chatState
        // No reply to team chat.
        guard let match = try findBotMatch(message, contexts: Self.replyChatContext),
            match.subtype & Self.teamChatSubtype == 0
        else { return .removed }
        let name = try botMatchVariable(match, Self.nameVariable, capacity: Self.netNameCapacity)
        var text = try botMatchVariable(match, Self.messageVariable, capacity: Self.messageCapacity)
        // A message from the bot itself.
        if bots.states[client].client == (try clientNumber(named: name)) { return .removed }
        text = try unifyWhiteSpaces(text)
        try services.update(&bots.variables.testReplyChat)
        // id passes no text for variables 0 to 5.
        let variables = ["", "", "", "", "", "", botName, name]
        let contexts = Int32(bitPattern: context)
        if bots.variables.testReplyChat.integer != 0 {
            setBotLibraryVariable("bot_testrchat", to: "1")
            let replied = try botReplyChat(
                chatState, message: text, matchContexts: contexts, synonymContexts: Self.replyContext,
                variables: variables)
            try botPrint(.message, replied ? "------------------------\n" : "**** no valid reply ****\n")
            return .kept
        }
        // At a valid chat position, not chatting already and not in team play.
        guard bots.states[client].node != .stand, try isValidChatPosition(client), !(try isTeamPlayOn()) else {
            return .kept
        }
        let character = bots.states[client].character
        let reply = try boundedCharacteristicFloat(character, .chatReply, minimum: 0, maximum: 1)
        guard random.fraction() < 1.5 / Float(botCount + 1), random.fraction() < reply,
            try botReplyChat(
                chatState, message: text, matchContexts: contexts, synonymContexts: Self.replyContext,
                variables: variables)
        else { return .kept }
        return .replied
    }

    /// Returns the part of `text` from byte `start` on.
    ///
    /// ```swift
    /// NativeGame.tail(of: "Sarge: hi", from: 7)  // "hi"
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text, one scalar per byte.
    ///   - start: The byte to start at; past the end gives an empty text.
    /// - Returns: The tail.
    static func tail(of text: String, from start: Int) -> String {
        String(gameBytes: text.gameBytes.dropFirst(start))
    }

    /// Returns `text` with its part from byte `start` on replaced, as id's in-place edits through a pointer
    /// into the message do.
    ///
    /// ```swift
    /// NativeGame.replacingTail(of: "Sarge: hi  there", from: 7, with: "hi there")  // "Sarge: hi there"
    /// ```
    ///
    /// - Parameters:
    ///   - text: The text, one scalar per byte.
    ///   - start: The byte the replaced part starts at.
    ///   - tail: The new part.
    /// - Returns: The text's first `start` bytes followed by `tail`.
    static func replacingTail(of text: String, from start: Int, with tail: String) -> String {
        String(gameBytes: Array(text.gameBytes.prefix(start)) + tail.gameBytes)
    }
}
