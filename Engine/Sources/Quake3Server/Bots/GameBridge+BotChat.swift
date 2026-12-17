// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_AI_*` chat cases)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

/// The game module's chat calls of the bot library, 507 to 524, 569 and 570 (`be_ai_chat.c`).
extension GameBridge {
    /// Carries out one of the chat calls.
    ///
    /// Texts the library changes in place (`UnifyWhiteSpaces`, `BotReplaceSynonyms`) and the structures it fills
    /// (`bot_match_t`, `bot_consolemessage_t`) are read from the module's memory and written back whole, so the
    /// bytes id's code leaves alone stay as they were.
    ///
    /// - Parameters:
    ///   - call: The call, one of the chat calls.
    ///   - words: Its words.
    ///   - machine: The module, which a bot's chat command reaches.
    /// - Returns: The answer: a handle, a number, a Boolean or a status; 0 for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    func performChatCall(
        _ call: BotIntelligenceCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .allocateChatState:
            return try withBotLibrary(in: &machine) { library, _ throws(EngineError) in
                library.allocateChatState()?.rawValue ?? 0
            }
        case .stringContains:
            let (text, part) = (try words.string(1, in: machine.memory), try words.string(2, in: machine.memory))
            return BotLibrary.stringContains(text, part, caseSensitive: try words.integer(3, in: machine.memory) != 0)
        case .findMatch:
            return try findMatch(words, in: &machine) ? 1 : 0
        case .matchVariable:
            try matchVariable(words, in: &machine)
            return 0
        case .unifyWhiteSpaces, .replaceSynonyms:
            try changeTextInPlace(call, words, in: &machine)
            return 0
        default:
            return try performChatStateCall(
                call, ChatStateHandle(rawValue: try words.integer(1, in: machine.memory)),
                words, in: &machine)
        }
    }

    /// Carries out one of the chat calls whose first word is a chat state.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - handle: The chat state.
    ///   - words: Its words.
    ///   - machine: The module.
    /// - Returns: The answer.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    private func performChatStateCall(
        _ call: BotIntelligenceCall, _ handle: ChatStateHandle, _ words: BotCallArguments,
        in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .freeChatState:
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.freeChatState(handle, world: world)
            }
        case .queueConsoleMessage:
            let (type, text) = (try words.integer(2, in: machine.memory), try words.string(3, in: machine.memory))
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.queueConsoleMessage(handle, type: type, text: text, world: world)
            }
        case .removeConsoleMessage:
            let message = try words.integer(2, in: machine.memory)
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.removeConsoleMessage(handle, message: message, world: world)
            }
        case .nextConsoleMessage:
            let address = try words.address(2, in: machine.memory)
            let message = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.nextConsoleMessage(handle, world: world)
            }
            guard let message else { return 0 }
            try machine.memory.writeBytes(Self.bytes(of: message), at: address)
            return message.handle
        case .consoleMessageCount:
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.consoleMessageCount(handle, world: world)
            }
        case .initialChat, .replyChat:
            return try chooseChat(call, handle, words, in: &machine)
        case .chatLength:
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.chatLength(handle, world: world)
            }
        case .enterChat:
            let (client, destination) = (
                try words.integer(2, in: machine.memory), try words.integer(3, in: machine.memory)
            )
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.enterChat(
                    handle, client: client, destination: ChatDestination(rawValue: destination) ?? .all, world: world)
            }
        case .loadChatFile:
            let (file, name) = (try words.string(2, in: machine.memory), try words.string(3, in: machine.memory))
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.loadChatFile(handle, file: file, name: name, world: world).rawValue
            }
        default:
            return try performChatSettingCall(call, handle, words, in: &machine)
        }
        return 0
    }

    /// Carries out the chat calls that set a bot's gender or name, count a kind's lines or take the bot's line.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - handle: The chat state.
    ///   - words: Its words.
    ///   - machine: The module.
    /// - Returns: The number of lines for ``BotIntelligenceCall/initialChatCount``; otherwise, 0.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    private func performChatSettingCall(
        _ call: BotIntelligenceCall, _ handle: ChatStateHandle, _ words: BotCallArguments,
        in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .setChatGender:
            let gender = ChatGender(rawValue: try words.integer(2, in: machine.memory)) ?? .genderless
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.setChatGender(handle, gender, world: world)
            }
        case .setChatName:
            let (name, client) = (try words.string(2, in: machine.memory), try words.integer(3, in: machine.memory))
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.setChatName(handle, name: name, client: client, world: world)
            }
        case .initialChatCount:
            let kind = try words.string(2, in: machine.memory)
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.initialChatCount(handle, kind: kind, world: world)
            }
        case .chatMessage:
            let (address, size) = (try words.address(2, in: machine.memory), try words.integer(3, in: machine.memory))
            let bytes = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.takeChatMessage(handle, capacity: Int(size), world: world)
            }
            if let bytes, !bytes.isEmpty { try machine.memory.writeBytes(bytes, at: address) }
        default:
            throw EngineError.drop("Bot library call \(call.rawValue) is not a chat call")
        }
        return 0
    }

    /// Builds a bot's opening line or reply (`BotInitialChat`, `BotReplyChat`), reading the up to eight texts of
    /// its variables, any of which may be a null pointer.
    ///
    /// - Parameters:
    ///   - call: ``BotIntelligenceCall/initialChat`` or ``BotIntelligenceCall/replyChat``.
    ///   - handle: The chat state.
    ///   - words: Its words.
    ///   - machine: The module.
    /// - Returns: For a reply, 1 if one was found and 0 if not; 0 for an opening line.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for a world's error.
    private func chooseChat(
        _ call: BotIntelligenceCall, _ handle: ChatStateHandle, _ words: BotCallArguments,
        in machine: inout VirtualMachine
    ) throws -> Int32 {
        let text = try words.string(2, in: machine.memory)
        let context = try words.integer(3, in: machine.memory)
        if call == .initialChat {
            var variables: [String?] = []
            for index in 4...11 { variables.append(try words.optionalString(index, in: machine.memory)) }
            try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.initialChat(handle, kind: text, context: context, variables: variables, world: world)
            }
            return 0
        }
        let variableContext = try words.integer(4, in: machine.memory)
        var variables: [String?] = []
        for index in 5...12 { variables.append(try words.optionalString(index, in: machine.memory)) }
        let isFound = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.replyChat(
                handle, to: text, matchContext: context, variableContext: variableContext, variables: variables,
                world: world)
        }
        return isFound ? 1 : 0
    }
}
