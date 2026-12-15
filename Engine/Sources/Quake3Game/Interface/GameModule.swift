// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that is a game module: what the server calls on it (`gameExport_t`, `g_public.h`), and the entities and
/// players it shares.
///
/// The bytecode module and the native one both conform, so the server runs either the same way (design doc D-5).
/// Each call can fail as id's `G_Error` does, which drops the level.
///
/// ```swift
/// try game.initialise(levelTime: 0, randomSeed: seed, isRestart: false)
/// try game.runFrame(levelTime: 100)
/// ```
public protocol GameModule: GameState, ~Copyable {
    /// Starts the game on a level (`GAME_INIT`).
    ///
    /// - Parameters:
    ///   - levelTime: The level's time in milliseconds.
    ///   - randomSeed: The seed of the module's random numbers.
    ///   - isRestart: Whether the level restarts (`map_restart`) rather than starts.
    /// - Throws: `EngineError` when the module stops.
    mutating func initialise(levelTime: Int32, randomSeed: Int32, isRestart: Bool) throws(EngineError)

    /// Ends the game on the level (`GAME_SHUTDOWN`).
    ///
    /// - Parameter isRestart: Whether the level will restart.
    /// - Throws: `EngineError` when the module stops.
    mutating func shutDown(isRestart: Bool) throws(EngineError)

    /// Asks the game to let a client in (`GAME_CLIENT_CONNECT`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - isFirstTime: Whether the client is new, rather than coming back after a level change.
    ///   - isBot: Whether the client is a bot.
    /// - Returns: Why the client is refused, or `nil` when it may come in.
    /// - Throws: `EngineError` when the module stops.
    mutating func connect(client: Int, isFirstTime: Bool, isBot: Bool) throws(EngineError) -> String?

    /// Puts a client in the world (`GAME_CLIENT_BEGIN`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module stops.
    mutating func begin(client: Int) throws(EngineError)

    /// Tells the game a client's user information changed (`GAME_CLIENT_USERINFO_CHANGED`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module stops.
    mutating func userInfoChanged(client: Int) throws(EngineError)

    /// Tells the game a client left (`GAME_CLIENT_DISCONNECT`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module stops.
    mutating func disconnect(client: Int) throws(EngineError)

    /// Runs a command a client sent, whose words the game reads from its services (`GAME_CLIENT_COMMAND`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module stops.
    mutating func command(client: Int) throws(EngineError)

    /// Moves a client by its last command (`GAME_CLIENT_THINK`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module stops.
    mutating func think(client: Int) throws(EngineError)

    /// Runs a frame of the game (`GAME_RUN_FRAME`).
    ///
    /// - Parameter levelTime: The level's time in milliseconds.
    /// - Throws: `EngineError` when the module stops.
    mutating func runFrame(levelTime: Int32) throws(EngineError)

    /// Offers the game a console command, whose words it reads from its services (`GAME_CONSOLE_COMMAND`).
    ///
    /// - Returns: `true` if the game ran it; otherwise, `false`.
    /// - Throws: `EngineError` when the module stops.
    mutating func consoleCommand() throws(EngineError) -> Bool

    /// Runs the bots' thinking (`BOTAI_START_FRAME`).
    ///
    /// - Parameter time: The level's time in milliseconds.
    /// - Returns: The module's answer, which the server ignores.
    /// - Throws: `EngineError` when the module stops.
    mutating func startBotFrame(time: Int32) throws(EngineError) -> Int32
}
