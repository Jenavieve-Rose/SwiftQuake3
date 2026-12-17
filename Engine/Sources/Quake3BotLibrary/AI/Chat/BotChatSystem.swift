// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`ichatdata`, `botchatstates`, `consolemessageheap`, `matchtemplates`,
// `synonyms`, `randomstrings`, `replychats`, `BotChatStateFromHandle`, `InitConsoleMessageHeap`,
// `BotQueueConsoleMessage`, `BotRemoveConsoleMessage`)

import Quake3Foundation

/// Everything the bot library's chat code holds: its files, the bots' chat states and the loaded chats.
///
/// id kept these in globals of `be_ai_chat.c`. ``BotLibrary`` owns one, filled by
/// ``BotLibrary/setUpChat(world:)`` and emptied by ``BotLibrary/shutDownChat(world:)``; the library's chat calls
/// work on it. A chat file's chat is kept in ``chats`` and shared through ``cache`` by every bot that loads the
/// same file and name, unless the library's `bot_reloadcharacters` variable is set.
///
/// ```swift
/// var library = BotLibrary(files: files)
/// _ = library.setUpChat(world: world)
/// let count = library.chat.synonyms.lists.count
/// ```
public struct BotChatSystem: Sendable {
    /// A loaded chat that later loads of the same file and name reuse (`bot_ichatdata_t`).
    struct CachedChat: Sendable, Equatable {
        /// The chat file's path below `botfiles`, at most 63 bytes.
        var file: String

        /// The chat's name, at most 63 bytes.
        var name: String

        /// The chat's index in ``BotChatSystem/chats``.
        var chat: Int
    }

    /// The number of chat states, and of cached chats (`MAX_CLIENTS`).
    static let stateCount = 64

    /// The synonym file's lists (`synonyms`).
    public internal(set) var synonyms = ChatSynonyms()

    /// The random-string file's lists (`randomstrings`).
    public internal(set) var randomStrings = ChatRandomStrings()

    /// The match file's templates in the file's order (`matchtemplates`).
    var templates: [ChatMatchTemplate] = []

    /// The reply-chat file's replies, the last in the file first (`replychats`).
    var replyChats: [ReplyChat] = []

    /// The loaded chats, `nil` where one was freed; chat states and cached chats hold indices into it.
    var chats: [InitialChat?] = []

    /// The cached chats, `nil` where a slot is free (`ichatdata`).
    var cache = [CachedChat?](repeating: nil, count: stateCount)

    /// The chat states by handle, `nil` where a handle is free; index 0 is never used (`botchatstates`).
    var states = [BotChatState?](repeating: nil, count: stateCount + 1)

    /// The number of console messages that can still be queued, over all states (`freeconsolemessages`).
    var freeConsoleMessages = 0

    /// Creates the chat code's state before setup: nothing loaded and no console messages to queue.
    public init() {}

    /// Returns the index of the chat state a handle names, or `nil` after reporting a bad handle
    /// (`BotChatStateFromHandle`).
    ///
    /// - Parameters:
    ///   - handle: The handle.
    ///   - world: Where a bad handle is reported.
    /// - Returns: The index in ``states``.
    func stateIndex(_ handle: ChatStateHandle, world: some BotLibraryImport) -> Int? {
        let index = Int(handle.rawValue)
        guard index > 0 && index <= Self.stateCount else {
            world.print(.fatal, "chat state handle \(handle.rawValue) out of range\n")
            return nil
        }
        guard states[index] != nil else {
            world.print(.fatal, "invalid chat state \(handle.rawValue)\n")
            return nil
        }
        return index
    }

    /// Adds a loaded chat to ``chats`` and returns its index, reusing a freed place.
    ///
    /// - Parameter chat: The chat.
    /// - Returns: Its index.
    mutating func store(_ chat: InitialChat) -> Int {
        if let free = chats.firstIndex(where: { $0 == nil }) {
            chats[free] = chat
            return free
        }
        chats.append(chat)
        return chats.count - 1
    }

    /// Lets go of a state's chat (`BotFreeChatFile`).
    ///
    /// id frees the chat's memory even when the cache still holds it; the port keeps a cached chat for the cache
    /// (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameter index: The state's index.
    mutating func freeChat(ofState index: Int) {
        guard let chat = states[index]?.chat else { return }
        if !cache.contains(where: { $0?.chat == chat }) { chats[chat] = nil }
        states[index]?.chat = nil
    }

    /// Queues a console message for a state, stamped with the time, unless every message is in use
    /// (`BotQueueConsoleMessage`).
    ///
    /// Handles count up from 1 and go back to 1 after 8,192.
    ///
    /// - Parameters:
    ///   - index: The state's index.
    ///   - type: The message's kind.
    ///   - text: The message's bytes, of which 256 at most are kept.
    ///   - time: The library's time in seconds.
    /// - Returns: `false` if no message was free; otherwise, `true`.
    mutating func queue(at index: Int, type: Int32, text: [UInt8], time: Float) -> Bool {
        guard freeConsoleMessages > 0, var state = states[index] else { return false }
        freeConsoleMessages -= 1
        state.messageHandle += 1
        if state.messageHandle <= 0 || state.messageHandle > 8192 { state.messageHandle = 1 }
        let kept = ChatText.string(text).prefix(BotConsoleMessage.textCapacity)
        state.consoleMessages.append(
            BotConsoleMessage(handle: state.messageHandle, time: time, type: type, text: String(gameBytes: kept)))
        states[index] = state
        return true
    }

    /// Removes a state's first console message with a handle, if there is one (`BotRemoveConsoleMessage`).
    ///
    /// - Parameters:
    ///   - index: The state's index.
    ///   - handle: The message's handle.
    mutating func removeMessage(at index: Int, handle: Int32) {
        guard let position = states[index]?.consoleMessages.firstIndex(where: { $0.handle == handle }) else { return }
        states[index]?.consoleMessages.remove(at: position)
        freeConsoleMessages += 1
    }
}
