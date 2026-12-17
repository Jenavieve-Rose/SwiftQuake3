// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Commands
import Quake3FileSystem
public import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

extension GameServer {
    /// Loads a map and starts a new level of the game on it (`SV_SpawnServer`, `sv_init.c`).
    ///
    /// The steps are id's, in id's order: the last level's module is shut down; the server starts if it hasn't;
    /// the configstrings are emptied and the files restarted; the map is loaded; a new module is started on it and
    /// runs three frames to settle; the entities linked then become the baselines; the clients that were
    /// connected are connected again; the module runs one more frame; and the variables that clients need are
    /// put in the first two configstrings.
    ///
    /// ```swift
    /// try server.spawn("q3dm1", frameTime: 0)
    /// ```
    ///
    /// - Parameters:
    ///   - mapName: The map's name, without `maps/` or `.bsp`.
    ///   - frameTime: The engine's frame time in milliseconds (`com_frameTime`), which becomes ``serverID``.
    ///   - isKillingBots: Whether the bots of the last level are dropped rather than brought along (`devmap` and
    ///     the single-player maps).
    /// - Throws: `EngineError.drop` when the map can't be loaded, and `EngineError` when the module fails.
    public mutating func spawn(_ mapName: String, frameTime: Int32, killingBots isKillingBots: Bool = false)
        throws(EngineError)
    {
        try shutDownGame()
        bridge.print("------ Server Initialization ------\n")
        bridge.print("Server: \(mapName)\n")
        bridge.world = nil
        if variables.number("sv_running") == 0 {
            try startUp()
        } else if let handle = variables.handle(of: "sv_maxclients"), variables.takeModification(of: handle) {
            try changeClientCount()
        }
        try clearLevel()

        let (map, checksum, entityText) = try loadMap(mapName)
        try variables.set("mapname", to: mapName)
        try variables.set("sv_mapChecksum", to: "\(checksum)")
        serverID = frameTime
        bridge.restartedServerID = frameTime
        bridge.checksumFeedServerID = frameTime
        try variables.set("sv_serverid", to: "\(serverID)")
        bridge.world = ServerWorld(map: map)
        bridge.levelEntityText = ScriptTokenizer(bytes: entityText)
        bridge.bots.entityText = entityText
        bridge.state = .loading

        try startGame()
        if let handle = variables.handle(of: "g_gametype") { _ = variables.takeModification(of: handle) }
        for _ in 0..<Self.settlingFrameCount {
            try runGameFrame(lasting: Self.settlingFrameTime, isRunningBots: true)
        }
        try createBaselines()
        let bridge = bridge
        try withGame { machine throws(EngineError) in
            try bridge.reconnectClients(killingBots: isKillingBots, in: &machine)
        }
        try runGameFrame(lasting: Self.settlingFrameTime, isRunningBots: true)
        try publishFiles()
        try publishInformation()
        bridge.state = .game
        bridge.print("-----------------------------------\n")
    }

    /// Forgets the last level before the next loads: the files' references, the snapshot store, the timing and
    /// the configstrings; then restarts the files with a new checksum feed (the middle of `SV_SpawnServer`,
    /// `sv_init.c`).
    ///
    /// The snapshot store's server bit flips, so that clients can tell the new level's snapshots from the old.
    ///
    /// - Throws: `EngineError` when a variable can't be set or the files can't restart.
    private mutating func clearLevel() throws(EngineError) {
        bridge.files.forgetReferences(.all)
        bridge.snapshots.nextEntity = 0
        bridge.snapshots.serverBit ^= SnapshotBuilder.serverCountFlag
        try variables.set("nextmap", to: "map_restart 0")
        bridge.state = .dead
        bridge.timeResidual = 0
        bridge.restartTime = 0
        bridge.configurationStrings = ConfigurationStrings()
        try variables.set("cl_paused", to: "0")
        bridge.checksumFeed = bridge.environment.checksumFeed()
        try bridge.files.restart(folders: bridge.files.folders, checksumFeed: bridge.checksumFeed)
        printNotices()
    }

    /// Stops the last level's game module (`SV_ShutdownGameProgs`, `sv_game.c`).
    ///
    /// - Throws: `EngineError` when the module fails while it shuts down.
    mutating func shutDownGame() throws(EngineError) {
        guard game != nil else { return }
        defer { game = nil }
        try withGame { game throws(EngineError) in try game.shutDown(isRestart: false) }
    }

    /// Makes the clients' slots and marks the server running (`SV_Startup`, `sv_init.c`).
    ///
    /// - Throws: `EngineError.fatal` when there is no room for a variable.
    private mutating func startUp() throws(EngineError) {
        let count = try ServerVariables.boundClientCount(minimum: 1, in: &variables)
        bridge.clients = Array(repeating: ServerClient(), count: count)
        bridge.snapshots.entityCapacity = SnapshotBuilder.entityCapacity(
            clientCount: count, isDedicated: variables.integer("dedicated") != 0)
        try variables.set("sv_running", to: "1")
    }

    /// Gives the server a new number of clients' slots, keeping the clients that are connected
    /// (`SV_ChangeMaxClients`, `sv_init.c`).
    ///
    /// - Throws: `EngineError.fatal` when there is no room for a variable.
    private mutating func changeClientCount() throws(EngineError) {
        let highest = bridge.clients.lastIndex { $0.connection >= .connected } ?? -1
        let count = try ServerVariables.boundClientCount(minimum: highest + 1, in: &variables)
        // Only connected clients are copied; the other slots start empty.
        let kept = bridge.clients.prefix(count).map { $0.connection >= .connected ? $0 : ServerClient() }
        bridge.clients = kept + Array(repeating: ServerClient(), count: count - kept.count)
        bridge.snapshots.entityCapacity = SnapshotBuilder.entityCapacity(
            clientCount: count, isDedicated: variables.integer("dedicated") != 0)
    }

    /// Reads a map for collision (`CM_LoadMap`, `cm_load.c`).
    ///
    /// - Parameter name: The map's name.
    /// - Returns: The map, the checksum of its file, and its entity text.
    /// - Throws: `EngineError.drop` when the file is missing or damaged.
    private func loadMap(_ name: String) throws(EngineError) -> (CollisionMap, Int32, [UInt8]) {
        let path = "maps/\(name).bsp"
        let contents: [UInt8]
        let file: BSPFile
        do {
            guard let bytes = try bridge.files.contents(of: path) else {
                throw EngineError.drop("Couldn't load \(path)")
            }
            contents = bytes
            file = try BSPFile(contents: bytes, file: path)
        } catch let error as EngineError {
            throw error
        } catch {
            throw .drop("\(error)")
        }
        let checksum = Int32(bitPattern: BlockChecksum.checksum(of: contents))
        return (try CollisionMap(file), checksum, file.entityText)
    }

    /// Starts a new game module on the level (`SV_InitGameProgs` and `SV_InitGameVM`, `sv_game.c`).
    ///
    /// - Throws: `EngineError.fatal` when the module can't be loaded, and `EngineError` when it fails.
    private mutating func startGame() throws(EngineError) {
        try variables.register("bot_enable", defaultValue: "1", flags: .latched)
        printNotices()
        bridge.bots.isEnabled = variables.integer("bot_enable") != 0
        let bridge = bridge
        if execution == .native {
            game = .native(NativeGame(services: bridge))
        } else {
            guard
                let loaded = try VirtualMachine.load(
                    .game, from: bridge.files, handler: bridge, execution: execution, translations: translations,
                    print: { bridge.print($0) })
            else { throw .fatal("VM_Create on game failed") }
            game = .bytecode(loaded)
        }
        try initialiseGame(isRestart: false)
    }

    /// Tells the game module to start the level, from the start of the level's entities and with no client in the
    /// world (`SV_InitGameVM`, `sv_game.c`).
    ///
    /// - Parameter isRestart: Whether the level restarts (`map_restart`) rather than starts.
    /// - Throws: `EngineError` when the module fails.
    mutating func initialiseGame(isRestart: Bool) throws(EngineError) {
        bridge.entityText = bridge.levelEntityText
        for client in bridge.clients.indices { bridge.clients[client].hasEntity = false }
        let (time, seed) = (time, bridge.environment.milliseconds())
        try withGame { game throws(EngineError) in
            try game.initialise(levelTime: time, randomSeed: seed, isRestart: isRestart)
        }
    }

    /// Takes each linked entity's state as its baseline, which clients get with the game state
    /// (`SV_CreateBaseline`, `sv_init.c`).
    ///
    /// - Throws: `EngineError.drop` when the module's entities aren't in its memory.
    private mutating func createBaselines() throws(EngineError) {
        guard var running = game.take() else { return }
        let layout = bridge.layout
        let baselines = Result { () throws(VMError.Reason) in try Self.linkedStates(among: layout, in: &running)
        }
        game = consume running
        do { bridge.baselines = try baselines.get() } catch { throw .drop("\(error)") }
    }

    /// Returns the state of each linked entity but the world's, after writing its number in it, as id does.
    ///
    /// - Parameters:
    ///   - layout: Where a bytecode module keeps its entities, and how many it uses.
    ///   - game: The module's entities.
    /// - Returns: A state for each entity number, `nil` where the entity isn't linked.
    /// - Throws: `VMError.Reason.invalidAddress` when the module doesn't have one of the entities it uses.
    private static func linkedStates<Game: GameState & ~Copyable>(
        among layout: GameStateLayout, in game: inout Game
    ) throws(VMError.Reason) -> [EntityState?] {
        var states = [EntityState?](repeating: nil, count: EntityState.maximumCount)
        for number in 1..<layout.entityCount {
            let entity = try game.entityHandle(number, in: layout)
            guard game.number(.isLinked, at: entity) != 0 else { continue }
            game.setNumber(.number, at: entity, to: Int32(number))
            states[number] = game.entityState(at: entity)
        }
        return states
    }

    /// Puts the archives that clients must have in the variables that tell them (`SV_SpawnServer`).
    ///
    /// - Throws: `EngineError.fatal` when there is no room for a variable.
    private mutating func publishFiles() throws(EngineError) {
        let files = bridge.files
        if variables.integer("sv_pure") != 0 {
            let checksums = files.archiveChecksums
            try variables.set("sv_paks", to: checksums)
            if checksums.isEmpty { bridge.print("WARNING: sv_pure set but no PK3 files loaded\n") }
            try variables.set("sv_pakNames", to: files.archiveNames)
            if variables.integer("dedicated") != 0 { files.touch("vm/cgame.qvm") }
        } else {
            try variables.set("sv_paks", to: "")
            try variables.set("sv_pakNames", to: "")
        }
        try variables.set("sv_referencedPaks", to: files.neededArchiveChecksums)
        try variables.set("sv_referencedPakNames", to: files.neededArchiveNames)
    }

    /// Puts the shared variables in the system information and the public ones in the server information
    /// (`SV_SpawnServer`).
    ///
    /// - Throws: `EngineError.drop` when an info string is too long.
    private mutating func publishInformation() throws(EngineError) {
        let system = variables.infoString(of: .systemInfo, size: .big).text
        variables.modifiedFlags.remove(.systemInfo)
        let server = variables.infoString(of: .serverInfo, size: .standard).text
        let bridge = bridge
        try withGame { machine throws(EngineError) in
            try bridge.setConfigurationString(system, at: ConfigurationStrings.systemInformation, in: &machine)
            try bridge.setConfigurationString(server, at: ConfigurationStrings.serverInformation, in: &machine)
        }
        variables.modifiedFlags.remove(.serverInfo)
        printNotices()
    }

    /// Prints the warnings that the variables and files left.
    private func printNotices() {
        bridge.printNotices()
        for notice in bridge.files.takeNotices() {
            if notice.isForDevelopers { bridge.printDeveloper(notice.text) } else { bridge.print(notice.text) }
        }
    }
}
