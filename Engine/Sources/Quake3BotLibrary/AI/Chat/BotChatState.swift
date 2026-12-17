// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`bot_chatstate_t`), game/be_ai_chat.h (`bot_consolemessage_t`, `CHAT_*`)

import Quake3Foundation

/// The handle of a bot's chat state, from 1 to 64, as the game holds it (`BotAllocChatState`).
///
/// The game gets one from ``BotLibrary/allocateChatState()`` and gives it back to every chat call. A handle made
/// from any other number is checked by each call, which then reports it as id's library did.
///
/// ```swift
/// guard let chat = library.allocateChatState() else { return }
/// library.setChatName(chat, name: "Sarge", client: 2, world: world)
/// ```
public struct ChatStateHandle: RawRepresentable, Hashable, Sendable {
    /// The number the game holds.
    public let rawValue: Int32

    /// Creates a handle from the game's number, which the calls check.
    ///
    /// - Parameter rawValue: The number.
    public init(rawValue: Int32) { self.rawValue = rawValue }
}

/// A bot's gender for chat, which reply chats' `female`, `male` and `it` keys test (`CHAT_GENDER*`).
public enum ChatGender: Int32, Sendable, CaseIterable {
    /// Neither, `it` (`CHAT_GENDERLESS`).
    case genderless = 0

    /// Female (`CHAT_GENDERFEMALE`).
    case female = 1

    /// Male (`CHAT_GENDERMALE`).
    case male = 2
}

/// Who a bot's chat line goes to (`CHAT_ALL`, `CHAT_TEAM`, `CHAT_TELL`).
public enum ChatDestination: Int32, Sendable, CaseIterable {
    /// Everyone, with `say` (`CHAT_ALL`).
    case all = 0

    /// The bot's team, with `say_team` (`CHAT_TEAM`).
    case team = 1

    /// One client, with `tell` (`CHAT_TELL`).
    case tell = 2
}

/// A message queued for a bot to read, as the game is given it (`bot_consolemessage_t`).
///
/// The game queues what each bot sees on its console with ``BotLibrary/queueConsoleMessage(_:type:text:world:)``
/// and reads the oldest with ``BotLibrary/nextConsoleMessage(_:world:)``.
public struct BotConsoleMessage: Sendable, Equatable {
    /// The size of ``text`` in id's structure, in bytes (`MAX_MESSAGE_SIZE`).
    public static let textCapacity = 256

    /// The message's handle in its chat state, from 1 to 8,192 (`handle`).
    public var handle: Int32

    /// When it was queued, in the library's seconds (`time`).
    public var time: Float

    /// Its kind, which the game chooses (`CMS_*` in `ai_main.h`).
    public var type: Int32

    /// Its text, at most 256 bytes as `strncpy` copied it (`message`).
    public var text: String

    /// Creates a message.
    ///
    /// - Parameters:
    ///   - handle: Its handle.
    ///   - time: When it was queued.
    ///   - type: Its kind.
    ///   - text: Its text.
    public init(handle: Int32, time: Float, type: Int32, text: String) {
        self.handle = handle
        self.time = time
        self.type = type
        self.text = text
    }
}

/// One bot's chat: who it is, the line it is about to say, its queued console messages and its chat file
/// (`bot_chatstate_t`).
struct BotChatState: Sendable, Equatable {
    /// The bot's gender for reply chats.
    var gender = ChatGender.genderless

    /// The bot's client number, which its lines are said as.
    var client: Int32 = 0

    /// The bot's name, at most 31 bytes, which reply chats' `name` keys look for.
    var name: [UInt8] = []

    /// The line being built, in its 256-byte buffer, which keeps what earlier lines left after the zero byte
    /// (`chatmessage`).
    var message = [UInt8](repeating: 0, count: ChatLineReader.capacity)

    /// The last console message handle given (`handle`).
    var messageHandle: Int32 = 0

    /// The queued console messages, oldest first.
    var consoleMessages: [BotConsoleMessage] = []

    /// The index of the bot's chat in ``BotChatSystem/chats``, or `nil` before a chat file is loaded (`chat`).
    var chat: Int?
}
