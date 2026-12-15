// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The game module the server runs: the retail bytecode or the native Swift port (design doc D-5).
///
/// `vm_game` chooses: 0 is the native module, 1 and 2 the bytecode interpreted or translated. The server calls
/// both through ``GameModule``, so nothing else of it knows which runs. Each call takes the module out, runs it and
/// puts it back, so that a failed call leaves it in place.
///
/// ```swift
/// var game = LoadedGame.native(NativeGame(services: bridge))
/// try game.initialise(levelTime: 0, randomSeed: seed, isRestart: false)
/// ```
enum LoadedGame: ~Copyable {
    /// The retail bytecode, interpreted or translated.
    case bytecode(VirtualMachine)

    /// The native port.
    case native(NativeGame)

    /// Runs a call on whichever module this is, and puts the module back even when the call fails.
    ///
    /// - Parameters:
    ///   - bytecode: The call on the bytecode.
    ///   - native: The same call on the native module.
    /// - Returns: The call's answer.
    /// - Throws: The error the call throws.
    mutating func run<Answer>(
        _ bytecode: (inout VirtualMachine) throws(EngineError) -> Answer,
        _ native: (inout NativeGame) throws(EngineError) -> Answer
    ) throws(EngineError) -> Answer {
        switch consume self {
        case .bytecode(var machine):
            do {
                let answer = try bytecode(&machine)
                self = .bytecode(machine)
                return answer
            } catch {
                self = .bytecode(machine)
                throw error
            }
        case .native(var game):
            do {
                let answer = try native(&game)
                self = .native(game)
                return answer
            } catch {
                self = .native(game)
                throw error
            }
        }
    }

    /// Changes whichever module this is.
    ///
    /// - Parameters:
    ///   - bytecode: The change to the bytecode.
    ///   - native: The same change to the native module.
    mutating func change(_ bytecode: (inout VirtualMachine) -> Void, _ native: (inout NativeGame) -> Void) {
        switch consume self {
        case .bytecode(var machine):
            bytecode(&machine)
            self = .bytecode(machine)
        case .native(var game):
            native(&game)
            self = .native(game)
        }
    }
}

extension LoadedGame {
    /// Reads the bytecode's memory, when this is the bytecode.
    ///
    /// - Parameter body: Reads the memory and returns what it found.
    /// - Returns: What `body` returned, or `nil` for the native module.
    func withMemory<Answer>(_ body: (borrowing VMMemory) -> Answer) -> Answer? {
        switch self {
        case .bytecode(let machine): body(machine.memory)
        case .native: nil
        }
    }

    /// Starts the module afresh for a `map_restart` (`VM_Restart`, `vm.c`).
    ///
    /// The bytecode gets its memory back as the file has it, and says so as id's engine does; the native module is
    /// made anew, which is what that reload does to id's globals.
    ///
    /// - Parameter print: Prints the bytecode's notices on the console.
    mutating func restart(print: (String) -> Void) {
        change(
            { machine in
                print("VM_Restart()\n")
                print("Loading vm file vm/qagame.qvm.\n")
                machine.restart()
            },
            { game in game.restart() })
    }
}

extension LoadedGame: GameModule {
    /// Starts the level.
    ///
    /// - Parameters:
    ///   - levelTime: The server's time in milliseconds.
    ///   - randomSeed: The seed of the module's random numbers.
    ///   - isRestart: Whether the level restarts rather than starts.
    /// - Throws: `EngineError` when the module fails.
    mutating func initialise(levelTime: Int32, randomSeed: Int32, isRestart: Bool) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in
                try game.initialise(levelTime: levelTime, randomSeed: randomSeed, isRestart: isRestart)
            },
            { (game) throws(EngineError) in
                try game.initialise(levelTime: levelTime, randomSeed: randomSeed, isRestart: isRestart)
            })
    }

    /// Ends the level.
    ///
    /// - Parameter isRestart: Whether the level restarts rather than ends.
    /// - Throws: `EngineError` when the module fails.
    mutating func shutDown(isRestart: Bool) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.shutDown(isRestart: isRestart) },
            { (game) throws(EngineError) in try game.shutDown(isRestart: isRestart) })
    }

    /// Lets a client in or refuses it.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - isFirstTime: Whether it connects for the first time this level.
    ///   - isBot: Whether it is a bot.
    /// - Returns: Why it is refused, or `nil`.
    /// - Throws: `EngineError` when the module fails.
    mutating func connect(client: Int, isFirstTime: Bool, isBot: Bool) throws(EngineError) -> String? {
        try run(
            { (game) throws(EngineError) in try game.connect(client: client, isFirstTime: isFirstTime, isBot: isBot) },
            { (game) throws(EngineError) in try game.connect(client: client, isFirstTime: isFirstTime, isBot: isBot) })
    }

    /// Puts a connected client into the game.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    mutating func begin(client: Int) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.begin(client: client) },
            { (game) throws(EngineError) in try game.begin(client: client) })
    }

    /// Reads a client's changed user information.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    mutating func userInfoChanged(client: Int) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.userInfoChanged(client: client) },
            { (game) throws(EngineError) in try game.userInfoChanged(client: client) })
    }

    /// Takes a client out of the game.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    mutating func disconnect(client: Int) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.disconnect(client: client) },
            { (game) throws(EngineError) in try game.disconnect(client: client) })
    }

    /// Runs a client's command.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    mutating func command(client: Int) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.command(client: client) },
            { (game) throws(EngineError) in try game.command(client: client) })
    }

    /// Moves a client by its latest command.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the module fails.
    mutating func think(client: Int) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.think(client: client) },
            { (game) throws(EngineError) in try game.think(client: client) })
    }

    /// Advances the level.
    ///
    /// - Parameter levelTime: The server's time in milliseconds.
    /// - Throws: `EngineError` when the module fails.
    mutating func runFrame(levelTime: Int32) throws(EngineError) {
        try run(
            { (game) throws(EngineError) in try game.runFrame(levelTime: levelTime) },
            { (game) throws(EngineError) in try game.runFrame(levelTime: levelTime) })
    }

    /// Runs a server console command the engine doesn't know.
    ///
    /// - Returns: `true` if the module ran it; otherwise, `false`.
    /// - Throws: `EngineError` when the module fails.
    mutating func consoleCommand() throws(EngineError) -> Bool {
        try run(
            { (game) throws(EngineError) in try game.consoleCommand() },
            { (game) throws(EngineError) in try game.consoleCommand() })
    }

    /// Runs the bots' thinking.
    ///
    /// - Parameter time: The server's time in milliseconds.
    /// - Returns: The module's answer.
    /// - Throws: `EngineError` when the module fails.
    mutating func startBotFrame(time: Int32) throws(EngineError) -> Int32 {
        try run(
            { (game) throws(EngineError) in try game.startBotFrame(time: time) },
            { (game) throws(EngineError) in try game.startBotFrame(time: time) })
    }
}
