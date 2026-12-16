// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the start-server menu keeps besides its items (`startserver_t`, `ui_startserver.c`).
///
/// The maps are those of the arena files that the chosen game type can be played on, four to a page; the
/// server options menu that follows reads the chosen one.
///
/// ```swift
/// let map = startServer.maps[Int(startServer.currentMap)]
/// ```
struct StartServerState {
    /// Whether the menu was opened from the server browser rather than the single-player menu (`multiplayer`).
    var isMultiplayer = false

    /// The chosen map's place in ``maps`` (`currentmap`).
    var currentMap: Int32 = 0

    /// The page shown, from 0 (`page`).
    var page: Int32 = 0

    /// The number of pages (`maxpages`).
    var pageCount: Int32 = 0

    /// The maps' names, each cut to 15 bytes and in capitals (`maplist` and `nummaps`).
    var maps: [String] = []

    /// The game types each map is for, one bit for each `GameType` (`mapGamebits`).
    var mapGameBits: [Int32] = []
}

/// The places of the server options menu's items, which depend on the game type and on whether the menu is for
/// multiplayer (the members of `serveroptions_t`, `ui_startserver.c`, in the order
/// `ServerOptions_MenuInit` adds them).
///
/// `nil` marks an item the menu doesn't have.
///
/// ```swift
/// if let place = serverOptions.places.playerTypes[slot] { menus[.serverOptions]?.items[place].value = 2 }
/// ```
struct ServerOptionsPlaces {
    /// The bot skill spin control (`botSkill`).
    var botSkill = 3

    /// The text over the first slot, `Human` or `Open` (`player0`).
    var player0 = 4

    /// Each slot's type spin control; the first slot has none (`playerType`).
    var playerTypes = [Int?](repeating: nil, count: NativeUserInterface.playerSlots)

    /// Each slot's name (`playerName`).
    var playerNames = [Int](repeating: 0, count: NativeUserInterface.playerSlots)

    /// Each slot's team spin control, in team games only (`playerTeam`).
    var playerTeams = [Int?](repeating: nil, count: NativeUserInterface.playerSlots)

    /// The frag limit field, except in capture the flag (`fraglimit`).
    var fragLimit: Int?

    /// The capture limit field, in capture the flag only (`flaglimit`).
    var flagLimit: Int?

    /// The time limit field (`timelimit`).
    var timeLimit = 0

    /// The friendly fire radio button, in team games only (`friendlyfire`).
    var friendlyFire: Int?

    /// The pure server radio button (`pure`).
    var pure = 0

    /// The dedicated spin control, for multiplayer only (`dedicated`).
    var dedicated: Int?

    /// The host name field, for multiplayer only (`hostname`).
    var hostName: Int?

    /// The PunkBuster spin control (`punkbuster`).
    var punkBuster = 0
}

/// What the server options menu keeps besides its items (`serveroptions_t`, `ui_startserver.c`).
///
/// The twelve slots are the players: the first is the human unless the server is dedicated, the others open,
/// bots or closed. A bot chosen in the bot select menu waits in ``newBotName`` until the menu next draws.
///
/// ```swift
/// serverOptions.playerNames[slot] = "sarge"
/// ```
struct ServerOptionsState {
    /// Whether the menu is for multiplayer (`multiplayer`).
    var isMultiplayer = false

    /// The game type, from `g_gameType` (`gametype`).
    var gameType: Int32 = 0

    /// The chosen map's name in capitals (`mapnamebuffer`).
    var mapName = ""

    /// Each slot's name, each cut to 15 bytes (`playerNameBuffers`).
    var playerNames = [String](repeating: "", count: NativeUserInterface.playerSlots)

    /// The host name the menu holds when it has no field for it.
    ///
    /// The buffer of the `hostname` field in `ui_startserver.c`.
    var hostName = ""

    /// Whether a bot was chosen and waits to be put in its slot (`newBot`).
    var isNewBot = false

    /// The slot whose bot is being chosen (`newBotIndex`).
    var newBotIndex: Int32 = 0

    /// The bot chosen (`newBotName`).
    var newBotName = ""

    /// Where the menu's items are.
    var places = ServerOptionsPlaces()
}

/// What the bot select menu keeps besides its items (`botSelectInfo_t`, `ui_startserver.c`).
///
/// The bots of the bot files are sorted by name and shown sixteen to a page, each as its model's icon and its
/// name.
///
/// ```swift
/// let chosen = botSelect.names[Int(botSelect.selectedModel) % NativeUserInterface.botsPerPage]
/// ```
struct BotSelectState {
    /// The number of bots (`numBots`).
    var botCount: Int32 = 0

    /// The page shown (`modelpage`).
    var page: Int32 = 0

    /// The number of pages (`numpages`).
    var pageCount: Int32 = 0

    /// The chosen bot's place in ``sortedNumbers`` (`selectedmodel`).
    var selectedModel: Int32 = 0

    /// The bots' numbers in the bot files, sorted by name (`sortedBotNums`).
    var sortedNumbers: [Int32] = []

    /// The icons shown on the page (`boticons`).
    var icons = [String](repeating: "", count: NativeUserInterface.botsPerPage)

    /// The names shown on the page, each cut to 15 bytes without colours (`botnames`).
    var names = [String](repeating: "", count: NativeUserInterface.botsPerPage)
}
