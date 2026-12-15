// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The retail game module as bytecode: its exports are `VM_Call`s with the numbers of `gameExport_t`, and what it
/// shares with the server is in its memory (design doc D-5).
///
/// The machine's handler is the server's ``GameBridge``, which answers the module's system calls while a call runs.
extension VirtualMachine: GameModule {
    /// Starts the game on a level (`GAME_INIT`).
    ///
    /// - Parameters:
    ///   - levelTime: The level's time in milliseconds.
    ///   - randomSeed: The seed of the module's random numbers.
    ///   - isRestart: Whether the level restarts rather than starts.
    /// - Throws: `EngineError` when the module fails.
    public mutating func initialise(levelTime: Int32, randomSeed: Int32, isRestart: Bool) throws(EngineError) {
        try export(.initialise, levelTime, randomSeed, isRestart ? 1 : 0)
    }

    /// Ends the game on the level (`GAME_SHUTDOWN`).
    ///
    /// - Parameter isRestart: Whether the level will restart.
    /// - Throws: `EngineError` when the module fails.
    public mutating func shutDown(isRestart: Bool) throws(EngineError) { try export(.shutdown, isRestart ? 1 : 0) }

    /// Asks the game to let a client in (`GAME_CLIENT_CONNECT`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - isFirstTime: Whether the client is new.
    ///   - isBot: Whether the client is a bot.
    /// - Returns: The reason the module gives for refusing, read from its memory (nothing when it can't be read), or
    ///   `nil` when it answers 0.
    /// - Throws: `EngineError` when the module fails.
    public mutating func connect(client: Int, isFirstTime: Bool, isBot: Bool) throws(EngineError) -> String? {
        let denied = try export(.clientConnect, Int32(client), isFirstTime ? 1 : 0, isBot ? 1 : 0)
        guard denied != 0 else { return nil }
        return (try? memory.string(at: VMAddress(rawValue: denied))) ?? ""
    }

    /// Puts a client in the world (`GAME_CLIENT_BEGIN`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    public mutating func begin(client: Int) throws(EngineError) { try export(.clientBegin, Int32(client)) }

    /// Tells the game a client's user information changed (`GAME_CLIENT_USERINFO_CHANGED`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    public mutating func userInfoChanged(client: Int) throws(EngineError) {
        try export(.clientUserInfoChanged, Int32(client))
    }

    /// Tells the game a client left (`GAME_CLIENT_DISCONNECT`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    public mutating func disconnect(client: Int) throws(EngineError) { try export(.clientDisconnect, Int32(client)) }

    /// Runs a command a client sent (`GAME_CLIENT_COMMAND`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    public mutating func command(client: Int) throws(EngineError) { try export(.clientCommand, Int32(client)) }

    /// Moves a client by its last command (`GAME_CLIENT_THINK`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    public mutating func think(client: Int) throws(EngineError) { try export(.clientThink, Int32(client)) }

    /// Runs a frame of the game (`GAME_RUN_FRAME`).
    ///
    /// - Parameter levelTime: The level's time in milliseconds.
    /// - Throws: `EngineError` when the module fails.
    public mutating func runFrame(levelTime: Int32) throws(EngineError) { try export(.runFrame, levelTime) }

    /// Offers the game a console command (`GAME_CONSOLE_COMMAND`).
    ///
    /// - Returns: `true` if the module answers that it ran it; otherwise, `false`.
    /// - Throws: `EngineError` when the module fails.
    public mutating func consoleCommand() throws(EngineError) -> Bool { try export(.consoleCommand) != 0 }

    /// Runs the bots' thinking (`BOTAI_START_FRAME`).
    ///
    /// - Parameter time: The level's time in milliseconds.
    /// - Returns: The module's answer.
    /// - Throws: `EngineError` when the module fails.
    public mutating func startBotFrame(time: Int32) throws(EngineError) -> Int32 {
        try export(.botStartFrame, time)
    }

    /// Calls the module, which may be waiting for a system call (`VM_Call`).
    ///
    /// - Parameters:
    ///   - export: What the module is to do.
    ///   - arguments: The numbers it gets.
    /// - Returns: The module's answer.
    /// - Throws: `EngineError` when the module fails.
    @discardableResult
    mutating func export(_ export: GameExport, _ arguments: Int32...) throws(EngineError) -> Int32 {
        do { return try call(export.rawValue, arguments: arguments) } catch { throw error.engineError }
    }

    /// Returns the handle of an entity (`SV_GentityNum`).
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - layout: Where the module said its entities are.
    /// - Returns: The address of the entity's first byte.
    /// - Throws: `GameStateError` when the entity isn't all in the memory.
    public func entity(_ number: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        try memory.entity(number, in: layout)
    }

    /// Returns the handle of a client's player state (`SV_GameClientNum`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - layout: Where the module said its players are.
    /// - Returns: The address of the state's first byte.
    /// - Throws: `GameStateError` when the state isn't all in the memory.
    public func player(_ client: Int, in layout: GameStateLayout) throws(GameStateError) -> GameEntityHandle {
        try memory.player(client, in: layout)
    }

    /// Returns a number of an entity, from the memory.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's address.
    /// - Returns: The number.
    public func number(_ field: SharedEntityNumber, at entity: GameEntityHandle) -> Int32 {
        memory.number(field, at: entity)
    }

    /// Writes a number of an entity in the memory.
    ///
    /// - Parameters:
    ///   - field: Which number.
    ///   - entity: The entity's address.
    ///   - value: The number.
    public mutating func setNumber(_ field: SharedEntityNumber, at entity: GameEntityHandle, to value: Int32) {
        memory.setNumber(field, at: entity, to: value)
    }

    /// Returns a vector of an entity, from the memory.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's address.
    /// - Returns: The vector.
    public func vector(_ field: SharedEntityVector, at entity: GameEntityHandle) -> Vector3 {
        memory.vector(field, at: entity)
    }

    /// Writes a vector of an entity in the memory.
    ///
    /// - Parameters:
    ///   - field: Which vector.
    ///   - entity: The entity's address.
    ///   - value: The vector.
    public mutating func setVector(_ field: SharedEntityVector, at entity: GameEntityHandle, to value: Vector3) {
        memory.setVector(field, at: entity, to: value)
    }

    /// Returns the part of an entity that clients get, from the memory.
    ///
    /// - Parameter entity: The entity's address.
    /// - Returns: The state.
    public func entityState(at entity: GameEntityHandle) -> EntityState { memory.entityState(at: entity) }

    /// Returns a player's state, from the memory.
    ///
    /// - Parameter player: The state's address.
    /// - Returns: The state.
    public func playerState(at player: GameEntityHandle) -> PlayerState { memory.playerState(at: player) }

    /// Writes a player's ping in the memory.
    ///
    /// - Parameters:
    ///   - ping: The time in milliseconds.
    ///   - player: The state's address.
    public mutating func setPing(_ ping: Int32, at player: GameEntityHandle) { memory.setPing(ping, at: player) }
}
