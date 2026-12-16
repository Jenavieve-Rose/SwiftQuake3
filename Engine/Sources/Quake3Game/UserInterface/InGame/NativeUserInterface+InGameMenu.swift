// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The in-game menu's items, as their `id`s in `ui_ingame.c`.
///
/// The cases are in the menu's order from the top, so ``NativeUserInterface/inGameMenu()`` lays them out from
/// `allCases`; the raw values are id's, which are not in that order.
///
/// ```swift
/// let item = InGameMenuItem(rawValue: identifier)  // .resume for 18
/// ```
enum InGameMenuItem: Int32, CaseIterable {
    /// The team choice, START (`ID_TEAM`).
    case team = 10

    /// The bots to add (`ID_ADDBOTS`).
    case addBots = 11

    /// The bots to remove (`ID_REMOVEBOTS`).
    case removeBots = 12

    /// The team orders (`ID_TEAMORDERS`).
    case teamOrders = 19

    /// The setup menu (`ID_SETUP`).
    case setup = 13

    /// The server's information (`ID_SERVERINFO`).
    case serverInformation = 14

    /// The question that restarts the level (`ID_RESTART`).
    case restart = 16

    /// Back to the game (`ID_RESUME`).
    case resume = 18

    /// Leaving the server (`ID_LEAVEARENA`).
    case leave = 15

    /// The question that quits the game (`ID_QUIT`).
    case quit = 17

    /// The item's text.
    var title: String {
        switch self {
        case .team: "START"
        case .addBots: "ADD BOTS"
        case .removeBots: "REMOVE BOTS"
        case .teamOrders: "TEAM ORDERS"
        case .setup: "SETUP"
        case .serverInformation: "SERVER INFO"
        case .restart: "RESTART ARENA"
        case .resume: "RESUME GAME"
        case .leave: "LEAVE ARENA"
        case .quit: "EXIT GAME"
        }
    }
}

extension NativeUserInterface {
    /// The configuration string of the server's information (`CS_SERVERINFO`).
    static let serverInformationString: Int32 = 0

    /// The first player's configuration string (`CS_PLAYERS`).
    static let playersString = Int32(GameConfigurationStrings.players)

    /// The size of id's buffers for an info string (`MAX_INFO_STRING`).
    static let informationCapacity = 1024

    /// Opens the in-game menu as the only menu, with the cursor near its top (`UI_InGameMenu` and
    /// `InGame_MenuInit`, `ui_ingame.c`).
    ///
    /// The bot items are grayed unless this machine runs a server with bots outside single player, the team orders
    /// unless the game is a team game the player is not watching, and the restart unless the server is local.
    ///
    /// ```swift
    /// try inGameMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func inGameMenu() throws(EngineError) {
        stack = []
        cursorX = 319
        cursorY = 80
        registerPictures([MenuArt.inGameFrame])
        menus[.inGame] = MenuFramework(wrapsAround: true)
        var frame = MenuItem(type: .bitmap, name: MenuArt.inGameFrame, x: 320 - 233, y: 240 - 166)
        frame.flags = .inactive
        frame.bitmap.width = 466
        frame.bitmap.height = 332
        try addItem(frame, to: .inGame)
        let isRunning = services.variableValue("sv_running") != 0
        let gameType = services.variableValue("g_gametype")
        let hasBots =
            isRunning && services.variableValue("bot_enable") != 0
            && gameType != Float(GameType.singlePlayer.rawValue)
        for (index, entry) in InGameMenuItem.allCases.enumerated() {
            var item = MenuItem(type: .proportionalText, x: 320, y: 88 + Int32(index) * 28)
            item.flags = [.centreJustify, .pulseIfFocus]
            item.identifier = entry.rawValue
            item.callback = .inGame
            item.text = MenuText(string: entry.title, style: [.centre, .smallFont], colour: Self.colourRed)
            switch entry {
            case .addBots where !hasBots, .removeBots where !hasBots: item.flags.insert(.grayed)
            case .teamOrders where !(gameType >= Float(GameType.team.rawValue)) || isSpectating():
                item.flags.insert(.grayed)
            case .restart where !isRunning: item.flags.insert(.grayed)
            default: break
            }
            try addItem(item, to: .inGame)
        }
        try pushMenu(.inGame)
    }

    /// Returns `true` if the player's own configuration string puts them among the spectators; otherwise,
    /// `false`.
    ///
    /// ```swift
    /// guard gameType >= GameType.team.rawValue, !isSpectating() else { return }
    /// ```
    ///
    /// - Returns: Whether the player only watches.
    func isSpectating() -> Bool {
        let player = information(Self.playersString + services.clientState().clientNumber)
        return NativeGame.value(of: "t", in: player).bytecodeInteger == Team.spectator.rawValue
    }

    /// Returns a configuration string as the module's 1,024-byte buffer holds it (`trap_GetConfigString`).
    ///
    /// ```swift
    /// let gameType = NativeGame.value(of: "g_gametype", in: information(Self.serverInformationString))
    /// ```
    ///
    /// - Parameter index: The string's number.
    /// - Returns: The string, cut to 1,023 bytes; empty when it was never set or is out of range.
    func information(_ index: Int32) -> String {
        let text = services.configurationString(index) ?? ""
        return String(gameBytes: Array(text.gameBytes.prefix(Self.informationCapacity - 1)))
    }

    /// Opens what an in-game item names (`InGame_Event`, `ui_ingame.c`).
    ///
    /// LEAVE ARENA queues the disconnection and leaves the menu open, as in id.
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the menu opened or the command fails.
    mutating func inGameMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let item = InGameMenuItem(rawValue: identifier) else { return }
        switch item {
        case .team: try teamMenu()
        case .setup: try setupMenu()
        case .leave: try services.executeText("disconnect\n", timing: .append)
        case .restart: try confirmMenu("RESTART ARENA?", drawing: nil, action: .restartArena)
        case .quit: try confirmMenu("EXIT GAME?", drawing: nil, action: .exitGame)
        case .serverInformation: try serverInformationMenu()
        case .addBots: try addBotsMenu()
        case .removeBots: try removeBotsMenu()
        case .teamOrders: try teamOrdersMenu()
        case .resume: try popMenu()
        }
    }
}
