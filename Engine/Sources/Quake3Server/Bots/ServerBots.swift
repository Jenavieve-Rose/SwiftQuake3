// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_bot.c (`bot_enable`, `botlib_export`), server/sv_game.c (`SV_InitGameProgs`)

import Quake3BotLibrary
import Quake3FileSystem

/// What the server keeps for bots: the bot library, whether bots are on, and the map's entity text for the library
/// (`sv_bot.c`).
///
/// The bridge makes it when the server starts, as `SV_Init` gets the library (`SV_BotInitBotLib`); the game module
/// sets the library up and shuts it down through its calls. Starting a level's game latches `bot_enable` into
/// ``isEnabled`` (`SV_InitGameProgs`); a `map_restart` keeps it.
///
/// ```swift
/// bridge.bots.isEnabled = variables.integer("bot_enable") != 0
/// ```
struct ServerBots {
    /// The bot library, which the server owns (audit A14.1).
    var library: BotLibrary

    /// A Boolean value that indicates whether bots are on for the running game: `bot_enable` when the game started
    /// (`bot_enable`, `sv_bot.c`).
    var isEnabled = false

    /// The map's entity text, which the library reads its items and movers from (`CM_EntityString`).
    var entityText: [UInt8] = []

    /// A Boolean value that indicates whether a call has taken ``library`` out to work on it.
    ///
    /// The library is taken out of the bridge while a call changes it, so that changing it doesn't copy it; a call
    /// that reaches the library again from inside, through a command the library runs for a bot, finds this set.
    var isLibraryInUse = false

    /// A library that is never set up, which stands in for ``library`` while a call has taken it out.
    ///
    /// It is made once, with the server, because making a library builds its preprocessor, movement and chat
    /// systems: a new one for every call cost about 4.5 ms, ten times a second, even with no bots in the game.
    let standIn: BotLibrary

    /// The commands the library ran for bots, each with what the server printed before it, when a test asks for
    /// them by setting this to an empty array; `nil`, the default, keeps nothing.
    ///
    /// id's capture writes each command where it happens (`BotClientCommand`, `sv_bot.c`, through
    /// `Reference/id/server_bots.c`); keeping the text printed before it puts the two in the same order here.
    var commandLog: [BotCommandRecord]?

    /// Creates the server's bot state, bots off, with a library that isn't set up (`SV_BotInitBotLib`).
    ///
    /// - Parameter files: The game's files, which the library reads.
    init(files: GameFileSystem) {
        library = BotLibrary(files: files)
        standIn = BotLibrary(files: files)
    }
}

/// A command the bot library ran for a bot, as ``ServerBots/commandLog`` keeps it.
struct BotCommandRecord: Equatable, Sendable {
    /// What the server printed after the record before it and before this command.
    var printedBefore: String

    /// The bot's client number.
    var client: Int32

    /// The command, as the bot's client sent it.
    var command: String
}
