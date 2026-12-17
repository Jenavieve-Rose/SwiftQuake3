// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotSetupChatAI`, `BotShutdownChatAI`, `BotLoadSynonyms`,
// `BotLoadRandomStrings`, `BotLoadMatchTemplates`, `BotLoadReplyChat`, `BotLoadInitialChat`, `BotLoadChatFile`,
// `BotCheckInitialChatIntegrety`, `BotCheckReplyChatIntegrety`)

import Quake3Foundation

extension BotLibrary {
    /// Reads the chat code's files and makes room for console messages (`BotSetupChatAI`).
    ///
    /// The files are below `botfiles`, named by the library variables `synfile`, `rndfile`, `matchfile` and
    /// `rchatfile` (`syn.c`, `rnd.c`, `match.c` and `rchat.c` by default); reply chats are skipped while `nochat` is
    /// set. A file that can't be read leaves its part empty, and the setup goes on. `max_messages` (1,024) console
    /// messages can be queued over all bots. As in the release build id shipped, no time is printed.
    ///
    /// ```swift
    /// _ = library.setUpChat(world: world)
    /// ```
    ///
    /// - Parameter world: Where the files' messages are printed.
    /// - Returns: ``BotLibraryStatus/noError``, as id's always does.
    @discardableResult
    public mutating func setUpChat(world: some BotLibraryImport) -> BotLibraryStatus {
        let synonymFile = variables.text("synfile", default: "syn.c")
        chat.synonyms = readTwice(synonymFile, world: world, ChatSynonyms.read) ?? ChatSynonyms()
        let randomFile = variables.text("rndfile", default: "rnd.c")
        chat.randomStrings = readTwice(randomFile, world: world, ChatRandomStrings.read) ?? ChatRandomStrings()
        chat.templates = readMatchTemplates(variables.text("matchfile", default: "match.c"), world: world)
        if variables.value("nochat", default: "0") == 0 {
            chat.replyChats = readReplyChats(variables.text("rchatfile", default: "rchat.c"), world: world)
        }
        let messages = Int32(truncatingLikeX86: Double(variables.value("max_messages", default: "1024")))
        chat.freeConsoleMessages = max(Int(messages), 0)
        return .noError
    }

    /// Frees every chat state but the last, the cached chats and the chat code's files (`BotShutdownChatAI`).
    ///
    /// As in id's code, the loop over states stops before handle 64, whose state is kept.
    ///
    /// - Parameter world: Where a state's messages are printed.
    public mutating func shutDownChat(world: some BotLibraryImport) {
        for handle in 0..<BotChatSystem.stateCount where chat.states[handle] != nil {
            freeChatState(ChatStateHandle(rawValue: Int32(handle)), world: world)
        }
        let kept = chat.states[BotChatSystem.stateCount]?.chat
        for cached in chat.cache.compactMap(\.self) where cached.chat != kept { chat.chats[cached.chat] = nil }
        chat.cache = [BotChatSystem.CachedChat?](repeating: nil, count: BotChatSystem.stateCount)
        chat.freeConsoleMessages = 0
        chat.templates = []
        chat.randomStrings = ChatRandomStrings()
        chat.synonyms = ChatSynonyms()
        chat.replyChats = []
    }

    /// Loads a chat of a bot's chat file into a state, or reuses one loaded before (`BotLoadChatFile`).
    ///
    /// While the library variable `bot_reloadcharacters` is 0 a chat is kept for any bot that loads the same file
    /// and name, in one of 64 places.
    ///
    /// ```swift
    /// library.loadChatFile(chat, file: "bots/sarge_t.c", name: "sarge", world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's chat state.
    ///   - file: The chat file below `botfiles`.
    ///   - name: The name of the chat in the file, compared without case.
    ///   - world: Where messages are printed.
    /// - Returns: ``BotLibraryStatus/noError``, or ``BotLibraryStatus/cannotLoadInitialChats``.
    @discardableResult
    public mutating func loadChatFile(
        _ handle: ChatStateHandle, file: String, name: String, world: some BotLibraryImport
    ) -> BotLibraryStatus {
        guard let index = chat.stateIndex(handle, world: world) else { return .cannotLoadInitialChats }
        chat.freeChat(ofState: index)
        let isReloading = variables.value(of: "bot_reloadcharacters") != 0
        var place: Int?
        if !isReloading {
            for (slot, cached) in chat.cache.enumerated() {
                guard let cached else {
                    if place == nil { place = slot }
                    continue
                }
                if cached.file == file && cached.name == name {
                    chat.states[index]?.chat = cached.chat
                    return .noError
                }
            }
            guard place != nil else {
                world.print(.fatal, "ichatdata table full; couldn't load chat \(name) from \(file)\n")
                return .cannotLoadInitialChats
            }
        }
        guard let loaded = readInitialChat(file, name: name, world: world) else {
            world.print(.fatal, "couldn't load chat \(name) from \(file)\n")
            return .cannotLoadInitialChats
        }
        let stored = chat.store(loaded)
        chat.states[index]?.chat = stored
        if let place {
            chat.cache[place] = BotChatSystem.CachedChat(
                file: String(gameBytes: file.gameBytes.prefix(63)), name: String(gameBytes: name.gameBytes.prefix(63)),
                chat: stored)
        }
        return .noError
    }

    /// Opens a file below `botfiles` with the library's precompiler, as the chat code's loaders do.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - world: Where a missing file is reported.
    /// - Returns: The source, or `nil` after reporting that it couldn't be loaded.
    private mutating func openChatFile(_ file: String, world: some BotLibraryImport) -> PrecompilerSource? {
        precompiler.environment.baseFolder = "botfiles"
        guard let source = precompiler.loadSource(file) else {
            world.print(.error, "counldn't load \(file)\n")
            return nil
        }
        return source
    }

    /// Reads a file twice, as id's loaders that sized their memory first did, printing each pass's messages, and
    /// prints that it was loaded.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - world: Where messages are printed.
    ///   - read: Reads one pass; called once or twice with the open file.
    /// - Returns: The second pass's result, or `nil` after a mistake.
    private mutating func readTwice<Result>(
        _ file: String, world: some BotLibraryImport, _ read: (inout PrecompilerSource) -> Result?
    ) -> Result? {
        var result: Result?
        for _ in 0..<2 {
            guard var source = openChatFile(file, world: world) else { return nil }
            result = read(&source)
            for message in source.takeMessages() { world.print(message.kind, message.text) }
            guard result != nil else { return nil }
        }
        world.print(.message, "loaded \(file)\n")
        return result
    }

    /// Reads the match templates (`BotLoadMatchTemplates`).
    ///
    /// - Parameters:
    ///   - file: The match file.
    ///   - world: Where messages are printed.
    /// - Returns: The templates, or none after a mistake.
    private mutating func readMatchTemplates(_ file: String, world: some BotLibraryImport) -> [ChatMatchTemplate] {
        guard var source = openChatFile(file, world: world) else { return [] }
        let templates = ChatMatchReader.readTemplates(from: &source)
        for message in source.takeMessages() { world.print(message.kind, message.text) }
        guard let templates else { return [] }
        world.print(.message, "loaded \(file)\n")
        return templates
    }

    /// Reads the reply chats, checking their lines with `bot_developer` set (`BotLoadReplyChat`).
    ///
    /// - Parameters:
    ///   - file: The reply-chat file.
    ///   - world: Where messages are printed.
    /// - Returns: The replies, the last first, or none after a mistake.
    private mutating func readReplyChats(_ file: String, world: some BotLibraryImport) -> [ReplyChat] {
        guard var source = openChatFile(file, world: world) else { return [] }
        let replies = ReplyChat.read(from: &source)
        for message in source.takeMessages() { world.print(message.kind, message.text) }
        guard let replies else { return [] }
        world.print(.message, "loaded \(file)\n")
        if developer != 0 {
            for line in replies.flatMap(\.lines) { chat.checkLine(line.text, random: &random, world: world) }
        }
        if replies.isEmpty { world.print(.message, "no rchats\n") }
        return replies
    }

    /// Reads the chat of one name from a bot's chat file, checking its lines with `bot_developer` set
    /// (`BotLoadInitialChat`).
    ///
    /// - Parameters:
    ///   - file: The chat file.
    ///   - name: The chat's name.
    ///   - world: Where messages are printed.
    /// - Returns: The chat, or `nil` when it couldn't be read or the file has no chat of the name.
    private mutating func readInitialChat(_ file: String, name: String, world: some BotLibraryImport) -> InitialChat? {
        var result: InitialChat?
        for _ in 0..<2 {
            guard var source = openChatFile(file, world: world) else { return nil }
            result = InitialChat.read(name, from: &source)
            for message in source.takeMessages() { world.print(message.kind, message.text) }
            guard let read = result else { return nil }
            guard read.isFound else {
                world.print(.error, "couldn't find chat \(name) in \(file)\n")
                return nil
            }
        }
        world.print(.message, "loaded \(name) from \(file)\n")
        if developer != 0, let result {
            for kind in result.kinds {
                for line in kind.lines { chat.checkLine(line.text, random: &random, world: world) }
            }
        }
        return result
    }
}
