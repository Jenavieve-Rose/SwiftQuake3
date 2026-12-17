// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
public import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation
import Quake3Networking
public import Quake3VM

/// A server that runs levels of the game module (`server_t` and `serverStatic_t`, `server.h`).
///
/// The server starts without a level. ``spawn(_:frameTime:)`` loads a map and starts a new game module on it, as
/// the `map` command does; each later call changes the map. ``GameBridge`` keeps what the module reaches with its
/// system calls, and this type keeps the module, the time and what lasts between levels.
///
/// ```swift
/// var server = try GameServer(variables: variables, files: files, environment: .stopped)
/// try server.spawn("q3dm1", frameTime: 0)
/// print(server.configurationString(at: ConfigurationStrings.serverInformation))
/// ```
public struct GameServer: ~Copyable {
    /// What the game module reaches through its system calls.
    let bridge: GameBridge

    /// The running game module, or `nil` before the first level.
    var game: LoadedGame?

    /// How the next level's game module runs: native, or bytecode interpreted or translated.
    ///
    /// It is read when a level starts, as `VM_Create` read `vm_game` (`vm.c`); the host sets it from `vm_game`
    /// before each `map` command.
    public var execution: VMExecution

    /// The modules translated to Swift, for ``execution`` `.translated`.
    let translations: [any TranslatedModule.Type]

    /// The server's time in milliseconds since it started (`svs.time`), which every level carries on.
    public internal(set) var time: Int32 {
        get { bridge.time }
        nonmutating set { bridge.time = newValue }
    }

    /// A Boolean value that indicates whether the server has started (`svs.initialized`).
    private var isStarted = false

    /// A Boolean value that indicates whether clients' snapshots are built and encoded at the same time
    /// (`com_parallel 1`) or one after another (`com_parallel 0`); both send the same bytes (D-11).
    public var isParallel = true

    /// The number of the running level, which clients send back (`sv.serverId`).
    public internal(set) var serverID: Int32 {
        get { bridge.serverID }
        nonmutating set { bridge.serverID = newValue }
    }

    /// The times the game runs before the clients' slots are reconnected, which settles the level
    /// (`SV_SpawnServer`).
    static let settlingFrameCount = 3

    /// The time of one of those frames, in milliseconds.
    static let settlingFrameTime: Int32 = 100

    /// Creates a server with no level, and registers its variables (`SV_Init`, `sv_init.c`).
    ///
    /// - Parameters:
    ///   - variables: The console variables, with the engine's already registered.
    ///   - files: The game's files.
    ///   - environment: The clocks and the source of checksum feeds.
    ///   - execution: How the game's bytecode is run.
    ///   - translations: The modules translated to Swift.
    /// - Throws: `EngineError.fatal` when there is no room for the server's variables.
    public init(
        variables: ConsoleVariables, files: GameFileSystem, environment: ServerEnvironment,
        execution: VMExecution = .translated, translations: [any TranslatedModule.Type] = []
    ) throws(EngineError) {
        var variables = variables
        try ServerVariables.register(in: &variables)
        bridge = GameBridge(variables: variables, files: files, environment: environment)
        self.execution = execution
        self.translations = translations
    }

    /// The console variables, as the server and its game left them.
    public var variables: ConsoleVariables {
        get { bridge.variables }
        nonmutating set { bridge.variables = newValue }
    }

    /// A Boolean value that indicates whether a level is running (`sv.state == SS_GAME`).
    public var isRunning: Bool { bridge.state == .game }

    /// Returns a configstring of the running level.
    ///
    /// - Parameter index: Its number.
    /// - Returns: The text, or an empty one when no configstring has that number.
    public func configurationString(at index: Int) -> String { bridge.configurationStrings[index] }

    /// Returns what was printed since the last time, and forgets it.
    ///
    /// - Returns: The text.
    public func takeOutput() -> String { bridge.takeOutput() }

    /// Runs the game module once, then the bots' frame when asked, and moves the server's time on by `duration`.
    ///
    /// Spawning a level runs the bots after each of its settling frames (`SV_SpawnServer`); a `map_restart`
    /// doesn't (`SV_MapRestart_f`).
    ///
    /// - Parameters:
    ///   - duration: The milliseconds since the last frame.
    ///   - isRunningBots: Whether the bots' frame follows at the same time (`SV_BotFrame`).
    /// - Throws: `EngineError` when the module fails.
    mutating func runGameFrame(lasting duration: Int32, isRunningBots: Bool = false) throws(EngineError) {
        let now = time
        try withGame { game throws(EngineError) in try game.runFrame(levelTime: now) }
        if isRunningBots { try runBotFrame(time: now) }
        time &+= duration
    }

    /// Runs work that needs the game module, and puts the module back whatever happens.
    ///
    /// - Parameter body: The work, which gets the module.
    /// - Returns: What the work returns.
    /// - Throws: `EngineError.drop` when there is no module, and whatever the work throws.
    mutating func withGame<Result>(
        _ body: (inout LoadedGame) throws(EngineError) -> Result
    ) throws(EngineError) -> Result {
        guard var running = game.take() else { throw .drop("The server has no game module") }
        let result: Result
        do {
            result = try body(&running)
        } catch {
            game = consume running
            throw error
        }
        game = consume running
        return result
    }
}
