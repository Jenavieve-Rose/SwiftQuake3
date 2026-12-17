// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the `trap_Bot*` and `trap_EA_*` calls), server/sv_bot.c (the server's answers)

public import Quake3BotLibrary
public import Quake3Foundation
public import Quake3Networking

/// A type that does for the native game module what the engine's bot-library calls do for the bytecode one: the
/// server's bot library and its bot clients (`BOTLIB_*`, `g_public.h`), as typed calls.
///
/// The server's bridge conforms, and its bytecode system calls come to the same work, so both modules get the same
/// answers (design doc D-5). The library itself is reached through ``withBotLibrary(in:_:)``, which hands over the
/// library and the world as its import for the length of one call; each part of the library, actions, area
/// awareness and AI, is a property of ``BotLibrary`` with its own methods. The few calls the server answers itself,
/// or answers before the library, are methods here.
///
/// ```swift
/// let status = try services.setUpBotLibrary(in: &game)
/// try services.withBotLibrary(in: &game) { library, world throws(EngineError) in
///     library.actions.attack(client: 2)
/// }
/// ```
public protocol GameBotServices: AnyObject {
    /// Sets the bot library up when bots are on (`trap_BotLibSetup`, `SV_BotLibSetup`).
    ///
    /// - Parameter game: The module, which the library's import reaches.
    /// - Returns: 0 with bots off; otherwise the library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library or the module fails.
    func setUpBotLibrary<Game: GameModule & ~Copyable>(in game: inout Game) throws(EngineError) -> Int32

    /// Shuts the bot library down (`trap_BotLibShutdown`, `SV_BotLibShutdown`).
    ///
    /// - Parameter game: The module, which the library's import reaches.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library or the module fails.
    func shutDownBotLibrary<Game: GameModule & ~Copyable>(in game: inout Game) throws(EngineError) -> Int32

    /// Sets one of the bot library's variables (`trap_BotLibVarSet`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: Its new text.
    /// - Returns: `BLERR_NOERROR`, 0.
    func setBotLibraryVariable(_ name: String, to value: String) -> Int32

    /// Returns one of the bot library's variables cut to a buffer (`trap_BotLibVarGet`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - capacity: The size of the module's buffer, with its zero byte.
    /// - Returns: The text, empty for a variable there isn't.
    func botLibraryVariable(_ name: String, capacity: Int) -> String

    /// Returns the number of an entity in a bot's last snapshot (`trap_BotGetSnapshotEntity`,
    /// `SV_BotGetSnapshotEntity`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - index: The entity's position in the snapshot.
    /// - Returns: The entity's number, or -1 past the snapshot's entities or for a client there isn't.
    func botSnapshotEntity(of client: Int, at index: Int) -> Int32

    /// Returns the next command the server sent a bot, cut to a buffer, and marks it read
    /// (`trap_BotGetServerCommand`, `SV_BotGetConsoleMessage`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - capacity: The size of the module's buffer, with its zero byte.
    /// - Returns: The command, or `nil` when the bot has read them all or the next is empty.
    /// - Throws: `EngineError.fatal` when there is a command and `capacity` is below 1 (`Q_strncpyz`).
    func botConsoleMessage(of client: Int, capacity: Int) throws(EngineError) -> String?

    /// Runs a bot's move, as a client's move from the network runs (`trap_BotUserCommand`, `SV_ClientThink`).
    ///
    /// - Parameters:
    ///   - command: The move.
    ///   - client: The bot's client number.
    ///   - game: The module, which thinks for the bot.
    /// - Throws: `EngineError` when the module fails.
    func botUserCommand<Game: GameModule & ~Copyable>(
        _ command: UserCommand, of client: Int, in game: inout Game
    ) throws(EngineError)

    /// Runs work on the bot library with the world as its import (`botlib_export_t`).
    ///
    /// The work gets the library to change and the world to pass to the library's calls; the world reaches the
    /// module, which is why the work can't take the module itself. An error the world meets, or a `PRT_EXIT`
    /// print, is thrown when the work returns.
    ///
    /// - Parameters:
    ///   - game: The module, which the world reaches.
    ///   - body: The work, called once with the library and the world; what it returns is returned.
    /// - Returns: What the work returns.
    /// - Throws: The work's error, the world's, or `EngineError.drop` when the library is already in use by a call
    ///   that reached it again.
    func withBotLibrary<Game: GameModule & ~Copyable, Result>(
        in game: inout Game, _ body: (inout BotLibrary, any BotLibraryImport) throws(EngineError) -> Result
    ) throws(EngineError) -> Result
}
