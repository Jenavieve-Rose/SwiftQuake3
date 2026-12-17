// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation

extension NativeGame {
    /// The retail module's name, `gamename` (`GAMEVERSION`, `g_local.h`).
    static let gameName = "baseq3"

    /// The date the retail module was built, which it prints and sets as `gamedate` (`__DATE__`).
    static let gameDate = "Sep 30 2002"

    /// How many entities hold dead players' bodies (`BODY_QUEUE_SIZE`).
    static let bodyQueueSize = 8

    /// Starts the level (`G_InitGame`, `g_main.c`).
    ///
    /// The steps keep id's order, since each can print, set variables or configuration strings, and the bytecode
    /// is the oracle for all of them: variables and bans, the level's globals, the log, the sessions, the entities
    /// and clients, the bodies, the items, the map's entities, then, with `bot_enable`, the bot AI.
    ///
    /// - Parameters:
    ///   - levelTime: The server's time, in milliseconds, at which the level starts.
    ///   - randomSeed: The seed of the module's random numbers.
    ///   - isRestart: Whether the level restarts (`map_restart`) rather than starts.
    /// - Throws: `EngineError` when an engine call fails or the map's entities are bad (`G_Error`).
    mutating func startLevel(levelTime: Int32, randomSeed: Int32, isRestart: Bool) throws(EngineError) {
        print("------- Game Initialization -------\n")
        print("gamename: %s\n", .string(Self.gameName))
        print("gamedate: %s\n", .string(Self.gameDate))
        random = GameRandom(seed: randomSeed)
        try registerVariables()
        try processIPBans()
        allocatedBytes = 0
        level = GameLevel()
        level.time = levelTime
        level.startTime = levelTime
        level.frySound = try soundIndex("sound/player/fry.wav")
        try openLog()
        initialiseWorldSession()
        entities = [GameEntity](repeating: GameEntity(), count: entities.count)
        clients = [GameClient](repeating: GameClient(), count: clients.count)
        level.maximumClients = Int(variable(.maximumClients).integer)
        for number in 0..<min(max(level.maximumClients, 0), clients.count) {
            entities[number].client = number
        }
        level.entityCount = Self.clientLimit
        services.locateEntities(count: level.entityCount)
        try initialiseBodyQueue()
        clearRegisteredItems()
        try spawnEntitiesFromText()
        findTeams()
        if variable(.gameType).integer >= GameType.team.rawValue { try initialiseTeamGame() }
        try saveRegisteredItems()
        print("-----------------------------------\n")
        if variable(.gameType).integer == GameType.singlePlayer.rawValue
            || services.variableInteger("com_buildScript") != 0
        {
            _ = try modelIndex(Self.podiumModel)
            _ = try soundIndex("sound/player/gurp1.wav")
            _ = try soundIndex("sound/player/gurp2.wav")
        }
        if services.variableInteger("bot_enable") != 0 {
            try setUpBotAI(isRestart: isRestart)
            try loadBotAIMap(isRestart: isRestart)
            try initialiseBots(isRestart: isRestart)
        }
    }

    /// Opens the log `g_log` names, unless the game is single player (part of `G_InitGame`).
    ///
    /// - Throws: `EngineError` when an engine call fails.
    private mutating func openLog() throws(EngineError) {
        let name = variable(.log).text
        guard variable(.gameType).integer != GameType.singlePlayer.rawValue, !name.isEmpty else {
            print("Not logging to disk.\n")
            return
        }
        let mode: GameFileMode = variable(.logSync).integer != 0 ? .appendingSynchronously : .appending
        level.logFile = try services.openFile(name, mode: mode)?.handle
        guard level.logFile != nil else {
            print("WARNING: Couldn't open logfile: %s\n", .string(name))
            return
        }
        try logPrint("------------------------------------------------------------\n")
        try logPrint("InitGame: %s\n", .string(services.serverInformation()))
    }

    /// Ends the level, closing the log and saving the clients' sessions (`G_ShutdownGame`, `g_main.c`).
    ///
    /// - Parameter isRestart: Whether the level restarts rather than ends.
    /// - Throws: `EngineError` when an engine call fails.
    mutating func endLevel(isRestart: Bool) throws(EngineError) {
        print("==== ShutdownGame ====\n")
        if let logFile = level.logFile {
            try logPrint("ShutdownGame:\n")
            try logPrint("------------------------------------------------------------\n")
            services.closeFile(logFile)
        }
        try writeSessionData()
        if services.variableInteger("bot_enable") != 0 { try shutDownBotAI(isRestart: isRestart) }
    }

    /// Prints a line to the log with the level's time in front, and to the console on a dedicated server
    /// (`G_LogPrintf`, `g_main.c`).
    ///
    /// The time is minutes, then seconds in two digits, in seven characters; id writes the message from the
    /// seventh byte, so after 999 minutes it overwrites the space.
    ///
    /// - Parameters:
    ///   - format: The message, with `vsprintf`'s specifiers.
    ///   - arguments: The values for the specifiers.
    /// - Throws: `EngineError` when the log can't be written.
    func logPrint(_ format: String, _ arguments: QVMArgument...) throws(EngineError) {
        var seconds = level.time / 1000
        let minutes = seconds / 60
        seconds -= minutes * 60
        let tens = seconds / 10
        seconds -= tens * 10
        let stamp = QVMFormat.format("%3i:%i%i ", .integer(minutes), .integer(tens), .integer(seconds))
        let message = QVMFormat.format(format, arguments: arguments)
        if variable(.dedicated).integer != 0 { services.print(message) }
        guard let logFile = level.logFile else { return }
        try services.writeFile(Array(stamp.gameBytes.prefix(7)) + message.gameBytes, to: logFile)
    }

    /// Reserves the entities that hold dead players' bodies (`InitBodyQue`, `g_client.c`).
    ///
    /// - Throws: `EngineError` when there is no free entity.
    private mutating func initialiseBodyQueue() throws(EngineError) {
        level.bodyQueueIndex = 0
        level.bodyQueue = []
        for _ in 0..<Self.bodyQueueSize {
            let body = try spawn()
            entities[body].classname = "bodyque"
            entities[body].neverFree = true
            level.bodyQueue.append(body)
        }
    }

    /// Marks only the machine gun and the gauntlet as used, which every player starts with
    /// (`ClearRegisteredItems`, `g_items.c`).
    private mutating func clearRegisteredItems() {
        registeredItems = [Bool](repeating: false, count: registeredItems.count)
        for weapon in [Weapon.machineGun, .gauntlet] {
            if let index = GameItem.index(arming: weapon) { registeredItems[index] = true }
        }
    }

    /// Tells clients which items the level uses, a `0` or `1` for each (`SaveRegisteredItems`, `g_items.c`).
    ///
    /// - Throws: `EngineError` when the configuration string can't be set.
    mutating func saveRegisteredItems() throws(EngineError) {
        print("%i items registered\n", .integer(Int32(registeredItems.count { $0 })))
        let flags = registeredItems.map { $0 ? "1" : "0" }.joined()
        try services.setConfigurationString(flags, at: GameConfigurationStrings.items, in: &self)
    }
}
