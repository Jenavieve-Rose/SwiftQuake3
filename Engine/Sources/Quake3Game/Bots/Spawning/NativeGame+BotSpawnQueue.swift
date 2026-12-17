// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_bot.c (`G_CheckBotSpawn`, `AddBotToSpawnQueue`, `G_RemoveQueuedBotBegin`,
// `PlayerIntroSound`, `G_SpawnBots`, `G_InitBots`)

import Quake3Commands
import Quake3Foundation

extension NativeGame {
    /// The delay before a single-player level's first bot enters, in milliseconds (`BOT_BEGIN_DELAY_BASE`).
    static let botBeginDelayBase: Int32 = 2000

    /// The delay between a single-player level's bots, in milliseconds (`BOT_BEGIN_DELAY_INCREMENT`).
    static let botBeginDelayIncrement: Int32 = 1500

    /// Keeps the number of players at `bot_minplayers`, then lets in each queued bot whose time came, announcing
    /// it in single player (`G_CheckBotSpawn`).
    ///
    /// - Throws: `EngineError` when the engine or spawning fails.
    mutating func checkBotSpawn() throws(EngineError) {
        try checkMinimumPlayers()
        for index in bots.spawnQueue.indices {
            let entry = bots.spawnQueue[index]
            guard entry.spawnTime != 0, entry.spawnTime <= level.time else { continue }
            try beginClient(entry.client)
            bots.spawnQueue[index].spawnTime = 0
            if variable(.gameType).integer == GameType.singlePlayer.rawValue {
                let information = try services.userInfo(of: entry.client)
                playIntroSound(Self.value(of: "model", in: information))
            }
        }
    }

    /// Queues a bot to enter after a delay, or lets it in now when the queue is full (`AddBotToSpawnQueue`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - delay: The milliseconds to wait.
    /// - Throws: `EngineError` when spawning fails.
    mutating func addBotToSpawnQueue(_ client: Int, delay: Int32) throws(EngineError) {
        if let index = bots.spawnQueue.firstIndex(where: { $0.spawnTime == 0 }) {
            bots.spawnQueue[index].spawnTime = level.time &+ delay
            bots.spawnQueue[index].client = client
            return
        }
        print("^3Unable to delay spawn\n")
        try beginClient(client)
    }

    /// Takes a disconnecting client's first entry out of the spawn queue, so that a freed slot isn't let in
    /// (`G_RemoveQueuedBotBegin`).
    ///
    /// id matches the first entry with the client's number, whether or not it is waiting.
    ///
    /// - Parameter client: The client number.
    mutating func removeQueuedBotBegin(_ client: Int) {
        guard let index = bots.spawnQueue.firstIndex(where: { $0.client == client }) else { return }
        bots.spawnQueue[index].spawnTime = 0
    }

    /// Plays the announcer's line for a model's skin, or the model for its default skin (`PlayerIntroSound`).
    ///
    /// ```swift
    /// playIntroSound("sarge/krusade")  // play sound/player/announce/krusade.wav
    /// ```
    ///
    /// - Parameter modelAndSkin: The model, and a skin after a slash.
    func playIntroSound(_ modelAndSkin: String) {
        let model = Array(modelAndSkin.gameBytes.prefix(Self.qualifiedPathCapacity - 1))
        var skin = model
        var name = model
        if let slash = model.lastIndex(of: UInt8(ascii: "/")) {
            name = Array(model[..<slash])
            skin = Array(model[(slash + 1)...])
        }
        if String(gameBytes: skin).matchesIgnoringCase("default") { skin = name }
        services.executeConsoleText(
            "play sound/player/announce/\(String(gameBytes: skin)).wav\n", timing: .append)
    }

    /// The size of id's buffer for a model or map name, with its zero byte (`MAX_QPATH`).
    static let qualifiedPathCapacity = 64

    /// Queues an `addbot` for each name of a single-player arena's list, each later than the last
    /// (`G_SpawnBots`).
    ///
    /// The skill is `g_spSkill`, kept within 1 to 5. As in id, a list that ends with spaces adds a bot without a
    /// name, which `addbot` refuses.
    ///
    /// - Parameters:
    ///   - list: The arena's `bots`, names separated by spaces.
    ///   - baseDelay: The first bot's delay, in milliseconds.
    /// - Throws: `EngineError` when a variable can't be set.
    mutating func spawnBots(_ list: String, baseDelay: Int32) throws(EngineError) {
        podiumPlayers = [nil, nil, nil]
        var skill = QVMLibrary.float(
            from: String(gameBytes: services.variableText("g_spSkill").gameBytes.prefix(127)))
        if skill < 1 {
            try services.setVariable("g_spSkill", to: "1")
            skill = 1
        } else if skill > 5 {
            try services.setVariable("g_spSkill", to: "5")
            skill = 5
        }
        let bytes = Array(list.gameBytes.prefix(Self.tokenCapacity - 1))
        var place = 0
        var delay = baseDelay
        while place < bytes.count {
            while place < bytes.count && bytes[place] == UInt8(ascii: " ") { place += 1 }
            let start = place
            while place < bytes.count && bytes[place] != UInt8(ascii: " ") { place += 1 }
            let name = String(gameBytes: bytes[start..<place])
            if place < bytes.count { place += 1 }
            let command = QVMFormat.format(
                "addbot %s %f free %i\n", .string(name), .float(skill), .integer(delay))
            services.executeConsoleText(command, timing: .insert)
            delay &+= Self.botBeginDelayIncrement
        }
    }

    /// Reads the bots and arenas, registers `bot_minplayers`, and in single player sets the arena's limits and
    /// queues its bots (`G_InitBots`).
    ///
    /// A training arena waits ten seconds more; a restart keeps the bots already in.
    ///
    /// ```swift
    /// try initialiseBots(isRestart: false)
    /// ```
    ///
    /// - Parameter isRestart: Whether the level restarts.
    /// - Throws: `EngineError` when a file is damaged, the pool runs out or a variable can't be set.
    mutating func initialiseBots(isRestart: Bool) throws(EngineError) {
        try loadBotInfos()
        try loadArenaInfos()
        bots.variables.minimumPlayers = try services.registerVariable(
            named: "bot_minplayers", defaultValue: "0", flags: [.serverInfo])
        guard variable(.gameType).integer == GameType.singlePlayer.rawValue else { return }
        let mapName = Self.value(of: "mapname", in: services.serverInformation())
        let map = String(gameBytes: mapName.gameBytes.prefix(Self.qualifiedPathCapacity - 1))
        guard let arena = arenaInformation(forMap: map) else { return }
        let value = { (key: String) -> String in arena.value(forKey: key) ?? "" }
        let fragLimit = QVMLibrary.integer(from: value("fraglimit"))
        try services.setVariable("fraglimit", to: fragLimit != 0 ? value("fraglimit") : "0")
        let timeLimit = QVMLibrary.integer(from: value("timelimit"))
        try services.setVariable("timelimit", to: timeLimit != 0 ? value("timelimit") : "0")
        if fragLimit == 0 && timeLimit == 0 {
            try services.setVariable("fraglimit", to: "10")
            try services.setVariable("timelimit", to: "0")
        }
        var baseDelay = Self.botBeginDelayBase
        if value("special").matchesIgnoringCase("training") { baseDelay += 10000 }
        if !isRestart { try spawnBots(value("bots"), baseDelay: baseDelay) }
    }
}
