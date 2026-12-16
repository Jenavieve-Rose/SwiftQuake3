// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the add-bots or the remove-bots menu keeps besides its items (`addBotsMenuInfo_t`, `ui_addbots.c`, and
/// `removeBotsMenuInfo_t`, `ui_removebots.c`).
///
/// Both menus show seven names at a time from a longer list of numbers, scrolled by their arrows. The add-bots
/// menu's numbers are bots in the arena files, sorted by name; the remove-bots menu's are the clients that are
/// bots.
///
/// ```swift
/// addBots = BotListState(count: Int32(gameInformation.bots.count), delay: 1000)
/// ```
struct BotListState {
    /// The number of bots in the list (`numBots`).
    var count: Int32 = 0

    /// The milliseconds before the next added bot joins, which grows by 1.5 seconds with each one (`delay`).
    var delay: Int32 = 0

    /// The place in the list of the first name shown (`baseBotNum`).
    var base: Int32 = 0

    /// The chosen name, from 0 to 6 among those shown (`selectedBotNum`).
    var selected: Int32 = 0

    /// The bots' numbers in the list's order, zeros past ``count`` as id's cleared array holds
    /// (`sortedBotNums` or `botClientNums`).
    var numbers = [Int32](repeating: 0, count: NativeUserInterface.maximumBots)

    /// The seven names shown, each cut to 31 bytes (`botnames`).
    var names = [String](repeating: "", count: NativeUserInterface.botLines)
}

/// What the server information menu keeps besides its items (`serverinfo_t`, `ui_serverinfo.c`).
///
/// ```swift
/// serverInformation = ServerInformationState(text: information(0), lineCount: 12)
/// ```
struct ServerInformationState {
    /// The server's information as the menu read it when it opened (`info`).
    var text = ""

    /// The number of keys, at most 16, which places the list down the screen (`numlines`).
    var lineCount: Int32 = 0
}

/// What the team orders menu keeps besides its items (`teamOrdersMenuInfo_t`, `ui_teamorders.c`).
///
/// The one list shows the bots first, then the orders for the game type.
///
/// ```swift
/// teamOrders.botNames = ["Everyone"]
/// ```
struct TeamOrdersState {
    /// The server's game type (`gametype`).
    var gameType: Int32 = 0

    /// The bots the orders can go to, `Everyone` first, each cut to 15 bytes; at most nine (`botNames` and
    /// `numBots`).
    var botNames: [String] = []

    /// The place of the chosen bot among ``botNames`` (`selectedBot`).
    var selectedBot: Int32 = 0
}
