// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

extension NativeGame: GameModule {
    /// Starts the level (`GAME_INIT`, `G_InitGame`).
    ///
    /// - Parameters:
    ///   - levelTime: The server's time in milliseconds.
    ///   - randomSeed: The seed of the module's random numbers.
    ///   - isRestart: Whether the level restarts rather than starts.
    /// - Throws: `EngineError` when the level can't start.
    public mutating func initialise(levelTime: Int32, randomSeed: Int32, isRestart: Bool) throws(EngineError) {
        try startLevel(levelTime: levelTime, randomSeed: randomSeed, isRestart: isRestart)
    }

    /// Ends the level (`GAME_SHUTDOWN`, `G_ShutdownGame`).
    ///
    /// - Parameter isRestart: Whether the level restarts rather than ends.
    /// - Throws: `EngineError` when an engine call fails.
    public mutating func shutDown(isRestart: Bool) throws(EngineError) {
        try endLevel(isRestart: isRestart)
    }

    /// Lets a client in or refuses it (`GAME_CLIENT_CONNECT`, `ClientConnect`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - isFirstTime: Whether it connects for the first time this level.
    ///   - isBot: Whether it is a bot.
    /// - Returns: Why it is refused, or `nil`.
    /// - Throws: `EngineError` as ``connectClient(_:isFirstTime:isBot:)`` throws it.
    public mutating func connect(client: Int, isFirstTime: Bool, isBot: Bool) throws(EngineError) -> String? {
        try connectClient(client, isFirstTime: isFirstTime, isBot: isBot)
    }

    /// Puts a connected client into the game (`GAME_CLIENT_BEGIN`, `ClientBegin`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` as ``beginClient(_:)`` throws it.
    public mutating func begin(client: Int) throws(EngineError) {
        try beginClient(client)
    }

    /// Reads a client's changed user information (`GAME_CLIENT_USERINFO_CHANGED`, `ClientUserinfoChanged`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` as ``takeUserInformation(of:)`` throws it.
    public mutating func userInfoChanged(client: Int) throws(EngineError) {
        try takeUserInformation(of: client)
    }

    /// Takes a client out of the game (`GAME_CLIENT_DISCONNECT`, `ClientDisconnect`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` as ``disconnectClient(_:)`` throws it.
    public mutating func disconnect(client: Int) throws(EngineError) {
        try disconnectClient(client)
    }

    /// Runs a client's command (`GAME_CLIENT_COMMAND`, `ClientCommand`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` as ``runClientCommand(_:)`` throws it.
    public mutating func command(client: Int) throws(EngineError) {
        try runClientCommand(client)
    }

    /// Moves a client by its latest command (`GAME_CLIENT_THINK`, `ClientThink`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` as ``thinkClient(_:)`` throws it.
    public mutating func think(client: Int) throws(EngineError) {
        try thinkClient(client)
    }

    /// Advances the level (`GAME_RUN_FRAME`, `G_RunFrame`).
    ///
    /// - Parameter levelTime: The server's time in milliseconds.
    /// - Throws: `EngineError` when the frame fails.
    public mutating func runFrame(levelTime: Int32) throws(EngineError) {
        try advance(to: levelTime)
    }

    /// Runs a server console command the engine doesn't know (`GAME_CONSOLE_COMMAND`, `ConsoleCommand`).
    ///
    /// - Returns: `true` if the module ran it; otherwise, `false`.
    /// - Throws: `EngineError` when the command fails, and `EngineError.drop` for the bot commands until Phase 14.
    public mutating func consoleCommand() throws(EngineError) -> Bool {
        try runConsoleCommand()
    }

    /// Runs the bots' thinking (`BOTAI_START_FRAME`, `BotAIStartFrame`).
    ///
    /// - Parameter time: The server's time in milliseconds.
    /// - Returns: The bot library's answer.
    /// - Throws: `EngineError.drop` until Phase 14 brings the bot library.
    public mutating func startBotFrame(time: Int32) throws(EngineError) -> Int32 {
        throw .drop("The bot library comes in Phase 14: BotAIStartFrame")
    }
}
