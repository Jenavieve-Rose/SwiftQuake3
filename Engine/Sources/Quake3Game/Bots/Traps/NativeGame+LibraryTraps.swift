// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (`trap_BotLib*`, `trap_BotAllocateClient`, `trap_BotGetSnapshotEntity`,
// `trap_BotGetServerCommand`, `trap_BotUserCommand`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

/// The bot AI's calls to the bot library and the server, typed (`trap_*`, `g_syscalls.c`).
///
/// Each trap the game's `ai_*.c` and `g_bot.c` make is a method of ``NativeGame`` in the files `Bots/Traps/`.
/// A trap reaches the library through ``GameBotServices/withBotLibrary(in:_:)``, with the library calls the
/// server's bridge makes for the bytecode (`GameBridge+Bot*.swift`), so that both modules get the same answers
/// (design doc D-5). A trap whose library code isn't ported yet throws ``botTrapNotPorted(_:comesWith:)`` as its
/// whole body, which is the one place to change when its chunk lands.
extension NativeGame {
    /// Returns the error of a trap whose library code a later chunk ports.
    ///
    /// ```swift
    /// throw Self.botTrapNotPorted("trap_AAS_Time", comesWith: "14.2")
    /// ```
    ///
    /// - Parameters:
    ///   - trap: id's name of the trap.
    ///   - chunk: The design doc's chunk that ports it.
    /// - Returns: `EngineError.drop`, naming both.
    static func botTrapNotPorted(_ trap: String, comesWith chunk: String) -> EngineError {
        .drop("\(trap) comes with \(chunk)")
    }

    /// Sets the bot library up, and returns its status (`trap_BotLibSetup`).
    ///
    /// - Returns: 0 with bots off; otherwise the library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library or the module fails.
    mutating func setUpBotLibrary() throws(EngineError) -> Int32 {
        try services.setUpBotLibrary(in: &self)
    }

    /// Shuts the bot library down, and returns its status (`trap_BotLibShutdown`).
    ///
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library or the module fails.
    @discardableResult
    mutating func shutDownBotLibrary() throws(EngineError) -> Int32 {
        try services.shutDownBotLibrary(in: &self)
    }

    /// Sets one of the bot library's variables (`trap_BotLibVarSet`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: Its new text.
    func setBotLibraryVariable(_ name: String, to value: String) {
        _ = services.setBotLibraryVariable(name, to: value)
    }

    /// Starts one of the bot library's frames, and returns its status (`trap_BotLibStartFrame`).
    ///
    /// - Parameter time: The level's time, in seconds.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library fails, which until 14.2–14.5 it does after setup.
    @discardableResult
    mutating func startBotLibraryFrame(time: Float) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            try library.startFrame(time: time, world: world).rawValue
        }
    }

    /// Loads a map's areas into the bot library, and returns its status (`trap_BotLibLoadMap`).
    ///
    /// - Parameter mapName: The map's name, without `maps/` or `.bsp`.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library fails, which until 14.2–14.5 it does after setup.
    @discardableResult
    mutating func loadBotLibraryMap(_ mapName: String) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            try library.loadMap(mapName, world: world).rawValue
        }
    }

    /// Gives the bot library an entity's state for this frame, or tells it the entity is gone, and returns its
    /// status (`trap_BotLibUpdateEntity`).
    ///
    /// The library checks the number, then links the state into the area awareness system's world.
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - state: What the library sees of it, or `nil` for an entity it shouldn't see.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library fails.
    @discardableResult
    mutating func updateBotLibraryEntity(_ entity: Int, state: BotEntityState?) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.updateEntity(Int32(entity), state: state, world: world).rawValue
        }
    }

    /// Gives a bot the first free client slot, and returns its number (`trap_BotAllocateClient`).
    ///
    /// - Returns: The slot, or `nil` when every slot is in use.
    mutating func allocateBotClient() -> Int? {
        services.allocateBotClient(in: &self)
    }

    /// Returns the number of an entity in a bot's last snapshot (`trap_BotGetSnapshotEntity`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - index: The entity's position in the snapshot.
    /// - Returns: The entity's number, or -1 past the snapshot's entities.
    func botSnapshotEntity(of client: Int, at index: Int) -> Int32 {
        services.botSnapshotEntity(of: client, at: index)
    }

    /// Returns the next command the server sent a bot, cut to a buffer, and marks it read
    /// (`trap_BotGetServerCommand`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - capacity: The size of id's buffer, with its zero byte.
    /// - Returns: The command, or `nil` when the bot has read them all.
    /// - Throws: `EngineError.fatal` when `capacity` is below 1.
    func botServerCommand(of client: Int, capacity: Int) throws(EngineError) -> String? {
        try services.botConsoleMessage(of: client, capacity: capacity)
    }

    /// Runs a bot's move, as a client's move from the network runs (`trap_BotUserCommand`).
    ///
    /// - Parameters:
    ///   - command: The move.
    ///   - client: The bot's client number.
    /// - Throws: `EngineError` when the module fails while it thinks for the bot.
    mutating func sendBotUserCommand(_ command: UserCommand, of client: Int) throws(EngineError) {
        try services.botUserCommand(command, of: client, in: &self)
    }
}
