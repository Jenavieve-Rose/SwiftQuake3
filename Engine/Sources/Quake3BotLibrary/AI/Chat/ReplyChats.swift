// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`RCKFL_*`, `bot_chatmessage_t`, `bot_replychatkey_t`, `bot_replychat_t`,
// `BotLoadReplyChat`)

import Quake3Foundation

/// A line a bot can say and when it last said it (`bot_chatmessage_t`).
struct ChatLine: Sendable, Equatable {
    /// The line, with its escapes for variables and random strings.
    var text: [UInt8]

    /// When the line was last chosen, in the library's seconds; -40 at first, so every line is old enough
    /// (`-2 * CHATMESSAGE_RECENTTIME`).
    var time: Float

    /// The seconds after a line is chosen before it is chosen freely again (`CHATMESSAGE_RECENTTIME`).
    static let recentTime: Float = 20

    /// Creates a line that has never been chosen.
    ///
    /// - Parameter text: The line.
    init(text: [UInt8]) {
        self.text = text
        time = -2 * Self.recentTime
    }
}

/// What a key of a reply chat looks for, and how it counts (`RCKFL_*`).
struct ReplyChatKeyFlags: OptionSet, Sendable, Hashable {
    /// The flags as id's code holds them.
    let rawValue: Int32

    /// The key must be there, prefix `&` (`RCKFL_AND`).
    static let and = ReplyChatKeyFlags(rawValue: 1)

    /// The key must not be there, prefix `!` (`RCKFL_NOT`).
    static let not = ReplyChatKeyFlags(rawValue: 2)

    /// The message must hold the bot's name, `name` (`RCKFL_NAME`).
    static let name = ReplyChatKeyFlags(rawValue: 4)

    /// The message must hold a word, a string (`RCKFL_STRING`).
    static let string = ReplyChatKeyFlags(rawValue: 8)

    /// The message must fit match pieces, `( ... )` (`RCKFL_VARIABLES`).
    static let variables = ReplyChatKeyFlags(rawValue: 16)

    /// The bot must be one of some names, `< ... >` (`RCKFL_BOTNAMES`).
    static let botNames = ReplyChatKeyFlags(rawValue: 32)

    /// The bot must be female, `female` (`RCKFL_GENDERFEMALE`).
    static let female = ReplyChatKeyFlags(rawValue: 64)

    /// The bot must be male, `male` (`RCKFL_GENDERMALE`).
    static let male = ReplyChatKeyFlags(rawValue: 128)

    /// The bot must be neither, `it` (`RCKFL_GENDERLESS`).
    static let genderless = ReplyChatKeyFlags(rawValue: 256)
}

/// One key of a reply chat (`bot_replychatkey_t`).
struct ReplyChatKey: Sendable, Equatable {
    /// What the key looks for, and its prefix.
    var flags: ReplyChatKeyFlags = []

    /// The word of a string key, or a bot-names key's names joined by backslashes.
    var text: [UInt8] = []

    /// The pieces of a match key.
    var pieces: [ChatMatchPiece] = []
}

/// Lines a bot can say in reply to a message that fits some keys, and how much the reply counts
/// (`bot_replychat_t`).
///
/// The library reads them from the reply-chat file (`rchat.c`) at the chat code's setup, and ``BotLibrary``
/// chooses among them in ``BotLibrary/replyChat(_:to:matchContext:variableContext:variables:world:)``.
///
/// ```swift
/// guard var source = precompiler.loadSource("rchat.c") else { return }
/// let replies = ReplyChat.read(from: &source)
/// ```
struct ReplyChat: Sendable, Equatable {
    /// The keys, the last in the file first, as id put each new key at the front.
    var keys: [ReplyChatKey] = []

    /// How much the reply counts against others that fit; the highest wins.
    var priority: Float = 0

    /// The lines, the last in the file first.
    var lines: [ChatLine] = []

    /// Returns the reply chats of a file, the last first, or `nil` after a mistake, which the precompiler reports
    /// (`BotLoadReplyChat`).
    ///
    /// Each reply is `[key, key, ...] = priority { line; line; ... }`. A key is a word in quotes, `name`, `female`,
    /// `male`, `it`, match pieces in parentheses or bot names in angle brackets, any of them after `&` or `!`.
    /// Doubtful key sets are reported as warnings (``ReplyChatKeyCheck``).
    ///
    /// - Parameter source: The file, read to its end.
    /// - Returns: The replies, or `nil`.
    static func read(from source: inout PrecompilerSource) -> [ReplyChat]? {
        var replies: [ReplyChat] = []
        var token = ScriptToken()
        while source.readToken(into: &token) {
            guard token.text == "[" else {
                source.error("expected [, found \(token.text)")
                return nil
            }
            var reply = ReplyChat()
            repeat {
                guard let key = readKey(from: &source) else { return nil }
                reply.keys.insert(key, at: 0)
                _ = source.checkToken(",")
            } while !source.checkToken("]")
            ReplyChatKeyCheck.check(reply.keys, in: &source)
            guard source.expectToken("="), source.expectToken(of: .number, subtype: 0, into: &token) else {
                return nil
            }
            reply.priority = Float(token.floatValue)
            guard source.expectToken("{") else { return nil }
            while !source.checkToken("}") {
                guard let line = ChatLineReader.read(from: &source) else { return nil }
                reply.lines.insert(ChatLine(text: line), at: 0)
            }
            replies.insert(reply, at: 0)
        }
        return replies
    }

    /// Reads one key of a reply chat.
    ///
    /// - Parameter source: The file, before the key.
    /// - Returns: The key, or `nil` after a mistake.
    private static func readKey(from source: inout PrecompilerSource) -> ReplyChatKey? {
        var key = ReplyChatKey()
        var token = ScriptToken()
        if source.checkToken("&") {
            key.flags.insert(.and)
        } else if source.checkToken("!") {
            key.flags.insert(.not)
        }
        if source.checkToken("name") {
            key.flags.insert(.name)
        } else if source.checkToken("female") {
            key.flags.insert(.female)
        } else if source.checkToken("male") {
            key.flags.insert(.male)
        } else if source.checkToken("it") {
            key.flags.insert(.genderless)
        } else if source.checkToken("(") {
            key.flags.insert(.variables)
            guard let pieces = ChatMatchReader.readPieces(until: ")", from: &source) else { return nil }
            key.pieces = pieces
        } else if source.checkToken("<") {
            key.flags.insert(.botNames)
            repeat {
                guard source.expectToken(of: .string, subtype: 0, into: &token) else { return nil }
                if !key.text.isEmpty { key.text.append(UInt8(ascii: "\\")) }
                key.text += token.text.withoutDoubleQuotes.gameBytes
            } while source.checkToken(",")
            guard source.expectToken(">") else { return nil }
        } else {
            key.flags.insert(.string)
            guard source.expectToken(of: .string, subtype: 0, into: &token) else { return nil }
            key.text = token.text.withoutDoubleQuotes.gameBytes
        }
        return key
    }
}
