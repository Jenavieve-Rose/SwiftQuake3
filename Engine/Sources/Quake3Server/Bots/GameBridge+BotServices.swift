// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_bot.c (`SV_BotLibSetup`, `SV_BotLibShutdown`, `SV_BotGetSnapshotEntity`,
// `SV_BotGetConsoleMessage`), server/sv_game.c (`BOTLIB_USER_COMMAND`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Game
import Quake3Networking

/// The bridge does for the native game module what the bot library's system calls do for the bytecode one (design
/// doc D-5); the system calls in ``GameBridge/performCoreCall(_:_:in:)`` and the others call the same functions.
extension GameBridge: GameBotServices {
    /// Sets the bot library up when bots are on (`SV_BotLibSetup`).
    ///
    /// - Parameter game: The module, which the library's import reaches.
    /// - Returns: 0 with bots off; otherwise the library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library or the module fails.
    func setUpBotLibrary<Game: GameModule & ~Copyable>(in game: inout Game) throws(EngineError) -> Int32 {
        guard bots.isEnabled else { return 0 }
        return try withBotLibrary(in: &game) { library, world throws(EngineError) in
            try library.setUp(world: world).rawValue
        }
    }

    /// Shuts the bot library down, whether or not bots are on (`SV_BotLibShutdown`).
    ///
    /// - Parameter game: The module, which the library's import reaches.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library or the module fails.
    func shutDownBotLibrary<Game: GameModule & ~Copyable>(in game: inout Game) throws(EngineError) -> Int32 {
        try withBotLibrary(in: &game) { library, world throws(EngineError) in
            try library.shutDown(world: world).rawValue
        }
    }

    /// Sets one of the bot library's variables (`Export_BotLibVarSet`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: Its new text.
    /// - Returns: `BLERR_NOERROR`, 0.
    func setBotLibraryVariable(_ name: String, to value: String) -> Int32 {
        bots.library.setVariable(name, to: value).rawValue
    }

    /// Returns one of the bot library's variables cut to a buffer (`Export_BotLibVarGet`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - capacity: The size of the module's buffer, with its zero byte.
    /// - Returns: The text, empty for a variable there isn't.
    func botLibraryVariable(_ name: String, capacity: Int) -> String {
        bots.library.variable(name, capacity: capacity)
    }

    /// Returns the number of an entity in a bot's last snapshot (`SV_BotGetSnapshotEntity`).
    ///
    /// The snapshot is the frame at the client's outgoing sequence, which the server keeps building for a bot
    /// because it never sends one.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - index: The entity's position in the snapshot.
    /// - Returns: The entity's number, or -1 past the snapshot's entities or for a client there isn't.
    func botSnapshotEntity(of client: Int, at index: Int) -> Int32 {
        guard isClient(client) else { return -1 }
        let sequence = clients[client].channel.channel.outgoingSequence
        let entities = clients[client].frames[Int(sequence) & (ClientFrame.count - 1)].entities
        guard entities.indices.contains(index) else { return -1 }
        return Int32(entities[index].number)
    }

    /// Returns the next command the server sent a bot, cut to a buffer, and marks it read
    /// (`SV_BotGetConsoleMessage`).
    ///
    /// Asking counts as hearing from the bot, as a packet would.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - capacity: The size of the module's buffer, with its zero byte.
    /// - Returns: The command, or `nil` when the bot has read them all, the next is empty, or there is no such
    ///   client.
    /// - Throws: `EngineError.fatal` when there is a command and `capacity` is below 1 (`Q_strncpyz`).
    func botConsoleMessage(of client: Int, capacity: Int) throws(EngineError) -> String? {
        guard isClient(client) else { return nil }
        clients[client].lastPacketTime = time
        guard clients[client].reliableAcknowledge != clients[client].reliableSequence else { return nil }
        clients[client].reliableAcknowledge &+= 1
        let text = clients[client][command: clients[client].reliableAcknowledge]
        guard !text.isEmpty else { return nil }
        guard capacity >= 1 else { throw .fatal("Q_strncpyz: destsize < 1") }
        return String(gameBytes: text.gameBytes.prefix(capacity - 1))
    }

    /// Runs a bot's move as a client's move from the network runs (`BOTLIB_USER_COMMAND`, `SV_ClientThink`).
    ///
    /// - Parameters:
    ///   - command: The move.
    ///   - client: The bot's client number; a number that names no slot is ignored.
    ///   - game: The module, which thinks for the bot.
    /// - Throws: `EngineError` when the module fails.
    func botUserCommand<Game: GameModule & ~Copyable>(
        _ command: UserCommand, of client: Int, in game: inout Game
    ) throws(EngineError) {
        guard isClient(client) else { return }
        try think(client, by: command, in: &game)
    }

    /// Runs work on the bot library with the world as its import, the library taken out of the bridge meanwhile.
    ///
    /// Taking the library out keeps changing it from copying it. A call that reaches the library again from inside,
    /// through a command it runs for a bot, would find it gone, so it ends the level instead.
    ///
    /// ```swift
    /// let status = try bridge.withBotLibrary(in: &machine) { library, world throws(EngineError) in
    ///     try library.startFrame(time: 1.5, world: world)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - game: The module, which the world reaches.
    ///   - body: The work, called once with the library and the world; what it returns is returned.
    /// - Returns: What the work returns.
    /// - Throws: The world's first error, else the work's; `EngineError.drop` when the library is in use.
    func withBotLibrary<Game: GameModule & ~Copyable, Result>(
        in game: inout Game, _ body: (inout BotLibrary, any BotLibraryImport) throws(EngineError) -> Result
    ) throws(EngineError) -> Result {
        guard !bots.isLibraryInUse else {
            throw .drop("The bot library was called again from inside one of its own calls")
        }
        return try withBotWorld(
            asking: { request throws(EngineError) in try self.answer(request, in: &game) }, body)
    }

    /// Runs work on the bot library with a world that answers through a closure, the library taken out of the
    /// bridge meanwhile.
    ///
    /// The bridge holds ``ServerBots/standIn`` until the work is done, so the work changes the only copy of the
    /// library, and nothing is made or freed for the call.
    ///
    /// - Parameters:
    ///   - ask: Answers the world's questions that need the module; it is called only while the work runs.
    ///   - body: The work, called once with the library and the world.
    /// - Returns: What the work returns.
    /// - Throws: The world's first error, else the work's.
    private func withBotWorld<Result>(
        asking ask: (BotWorldRequest) throws(EngineError) -> BotWorldAnswer,
        _ body: (inout BotLibrary, any BotLibraryImport) throws(EngineError) -> Result
    ) throws(EngineError) -> Result {
        try withoutActuallyEscaping(ask) { (ask) throws(EngineError) -> Result in
            let world = ServerBotWorld(bridge: self, answer: ask)
            var library = bots.library
            bots.library = bots.standIn
            bots.isLibraryInUse = true
            defer {
                bots.library = library
                bots.isLibraryInUse = false
            }
            let result: Result
            do throws(EngineError) {
                result = try body(&library, world)
            } catch {
                throw world.error ?? error
            }
            if let error = world.error { throw error }
            return result
        }
    }
}
