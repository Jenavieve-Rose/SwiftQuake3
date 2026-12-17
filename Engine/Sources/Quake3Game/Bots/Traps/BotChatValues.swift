// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_ai_chat.h (`bot_consolemessage_t`, `bot_match_t`, `bot_matchvariable_t`, `CHAT_*`,
// `MAX_MESSAGE_SIZE`, `MAX_MATCHVARIABLES`), game/botlib.h (`CMS_*`)

import Quake3Foundation

/// A message waiting in a bot's console queue (`bot_consolemessage_t`, `be_ai_chat.h`).
///
/// The game queues what the server prints and says to a bot with ``NativeGame/queueBotConsoleMessage(_:kind:_:)``;
/// the chat AI (14.9e) and the commands (14.9f) read the oldest with ``NativeGame/nextBotConsoleMessage(_:)`` and
/// remove it by ``handle``.
///
/// ```swift
/// while let message = try nextBotConsoleMessage(chatState) {
///     try removeBotConsoleMessage(chatState, handle: message.handle)
/// }
/// ```
struct BotConsoleMessage: Sendable, Equatable {
    /// The longest message the library keeps, with its zero byte (`MAX_MESSAGE_SIZE`).
    static let capacity = 256

    /// The message's number in the queue (`handle`).
    var handle: Int32 = 0

    /// The library's time when it was queued (`time`).
    var time: Float = 0

    /// What kind of message it is (`type`).
    var kind = BotConsoleMessageKind.normal

    /// The text (`message`).
    var text = ""
}

/// What kind of message a bot's console queue holds (`CMS_*`, `botlib.h`).
///
/// ```swift
/// try queueBotConsoleMessage(chatState, kind: .chat, text)
/// ```
enum BotConsoleMessageKind: Int32, Sendable, CaseIterable {
    /// A print from the server (`CMS_NORMAL`).
    case normal = 0

    /// A chat from a player (`CMS_CHAT`).
    case chat = 1
}

/// Whom a bot's chat goes to (`CHAT_ALL`, `CHAT_TEAM`, `CHAT_TELL`, `be_ai_chat.h`).
///
/// ```swift
/// try enterBotChat(chatState, client: client, to: .team)
/// ```
enum BotChatDestination: Int32, Sendable, CaseIterable {
    /// Everyone (`CHAT_ALL`).
    case everyone = 0

    /// The bot's team (`CHAT_TEAM`).
    case team = 1

    /// One player (`CHAT_TELL`).
    case tell = 2
}

/// The gender a bot's chats use for its pronouns (`CHAT_GENDER*`, `be_ai_chat.h`).
///
/// ```swift
/// try setBotChatGender(chatState, .female)
/// ```
enum BotChatGender: Int32, Sendable, CaseIterable {
    /// Neither (`CHAT_GENDERLESS`).
    case genderless = 0

    /// Female (`CHAT_GENDERFEMALE`).
    case female = 1

    /// Male (`CHAT_GENDERMALE`).
    case male = 2
}

/// A message matched against the chat AI's match templates (`bot_match_t`, `be_ai_chat.h`).
///
/// ``NativeGame/findBotMatch(_:contexts:)`` returns one, with the template's type and subtype and the places in the
/// text of up to ``variableCapacity`` variables, such as a name or an item; ``NativeGame/botMatchVariable(_:_:capacity:)``
/// reads a variable's text. The port names it for messages, so that it is never taken for the library's own types.
///
/// ```swift
/// if let match = try findBotMatch(text, contexts: contexts) {
///     let name = try botMatchVariable(match, 0, capacity: 36)
/// }
/// ```
struct BotMessageMatch: Sendable, Equatable {
    /// The most variables one match has (`MAX_MATCHVARIABLES`).
    static let variableCapacity = 8

    /// The matched text (`string`).
    var text = ""

    /// The template's message type, a `MSG_*` number of `match.h` (`type`).
    var type: Int32 = 0

    /// The template's subtype, `ST_*` bits of `match.h` (`subtype`).
    var subtype: Int32 = 0

    /// Where each variable is in ``text``: its byte offset, or -1 for none, and its length (`variables`).
    var variables = [(offset: Int32, length: Int32)](repeating: (-1, 0), count: Self.variableCapacity)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text == rhs.text && lhs.type == rhs.type && lhs.subtype == rhs.subtype
            && lhs.variables.elementsEqual(rhs.variables) { $0 == $1 }
    }
}

extension NativeGame {
    /// Returns the text before the first zero byte of a C buffer, one scalar per byte.
    ///
    /// ```swift
    /// NativeGame.chatText([104, 105, 0, 33])  // "hi"
    /// ```
    ///
    /// - Parameter bytes: The buffer.
    /// - Returns: The text.
    static func chatText(_ bytes: [UInt8]) -> String { String(gameBytes: bytes.prefix { $0 != 0 }) }
}
