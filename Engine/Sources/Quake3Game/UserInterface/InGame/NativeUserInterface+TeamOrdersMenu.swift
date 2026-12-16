// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the team orders menu's one list shows, as the list's `id`s in `ui_teamorders.c`.
///
/// The list starts with the bots; choosing one shows the orders of the server's game type.
///
/// ```swift
/// let shown = TeamOrdersList(rawValue: list.identifier) ?? .bots
/// ```
enum TeamOrdersList: Int32 {
    /// The bots to give orders to (`ID_LIST_BOTS`).
    case bots = 10

    /// The capture the flag orders (`ID_LIST_CTF_ORDERS`).
    case captureTheFlagOrders = 11

    /// The team deathmatch orders (`ID_LIST_TEAM_ORDERS`).
    case teamOrders = 12

    /// The orders as the list shows them, or `nil` for the bots (`ctfOrders` and `teamOrders`).
    var titles: [String]? {
        switch self {
        case .bots: nil
        case .captureTheFlagOrders:
            [
                "I Am the Leader", "Defend the Base", "Follow Me", "Get Enemy Flag", "Camp Here", "Report",
                "I Relinquish Command",
            ]
        case .teamOrders: ["I Am the Leader", "Follow Me", "Roam", "Camp Here", "Report", "I Relinquish Command"]
        }
    }

    /// What each order says to the team, a `%s` standing for the bot's name (`ctfMessages` and `teamMessages`).
    var messages: [String] {
        switch self {
        case .bots: []
        case .captureTheFlagOrders:
            [
                "i am the leader", "%s defend the base", "%s follow me", "%s get enemy flag", "%s camp here",
                "%s report", "i stop being the leader",
            ]
        case .teamOrders:
            ["i am the leader", "%s follow me", "%s roam", "%s camp here", "%s report", "i stop being the leader"]
        }
    }
}

extension NativeUserInterface {
    /// The place of the list among the team orders menu's items, after the banner and the frame.
    static let teamOrdersListIndex = 2

    /// The most names in the team orders' list of bots, `Everyone` included.
    static let maximumOrderedBots = 9

    /// Opens the team orders if the game is a team game the player is in (`UI_TeamOrdersMenu_f`,
    /// `ui_teamorders.c`).
    ///
    /// ```swift
    /// case "ui_teamorders": try teamOrdersMenuCommand()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func teamOrdersMenuCommand() throws(EngineError) {
        let gameType = NativeGame.value(of: "g_gametype", in: information(Self.serverInformationString))
            .bytecodeInteger
        guard gameType >= GameType.team.rawValue, !isSpectating() else { return }
        try teamOrdersMenu()
    }

    /// Opens the team orders over the game, with the bots listed first (`UI_TeamOrdersMenu` and
    /// `UI_TeamOrdersMenu_Init`, `ui_teamorders.c`).
    ///
    /// ```swift
    /// try teamOrdersMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func teamOrdersMenu() throws(EngineError) {
        registerPictures([MenuArt.inGameFrame, "menu/art/back_0", "menu/art/back_1"])
        menus[.teamOrders] = MenuFramework(key: .teamOrders)
        buildOrderedBots()
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "TEAM ORDERS", style: .centre, colour: Self.colourWhite)
        var frame = MenuItem(type: .bitmap, name: MenuArt.inGameFrame, x: 320 - 233, y: 240 - 166)
        frame.flags = .inactive
        frame.bitmap.width = 466
        frame.bitmap.height = 332
        var list = MenuItem(type: .scrollList, x: 320 - 64, y: 120)
        list.flags = .pulseIfFocus
        list.ownerDraw = .teamOrdersList
        list.callback = .teamOrdersList
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: 0, callback: .teamOrdersBack, onRight: false)
        for item in [banner, frame, list, back] { try addItem(item, to: .teamOrders) }
        guard var shown = item(.teamOrders, Self.teamOrdersListIndex) else { return }
        shown.left = 220
        shown.top = shown.y
        shown.right = 420
        setOrdersList(.bots, of: &shown)
        store(shown, in: .teamOrders, at: Self.teamOrdersListIndex)
        try pushMenu(.teamOrders)
    }

    /// Lists `Everyone`, then the bots on the player's team (`UI_TeamOrdersMenu_BuildBotList`,
    /// `ui_teamorders.c`).
    ///
    /// id resets the player's team to the spectators' for every client it reads, after the player's own string
    /// would have set it, so a bot's team, a character, never matches and only `Everyone` is listed. The port
    /// reads the strings the same way.
    private mutating func buildOrderedBots() {
        let server = information(Self.serverInformationString)
        let clientCount = NativeGame.value(of: "sv_maxclients", in: server).bytecodeInteger
        let clientNumber = services.clientState().clientNumber
        teamOrders = TeamOrdersState(
            gameType: NativeGame.value(of: "g_gametype", in: server).bytecodeInteger, botNames: ["Everyone"])
        var client: Int32 = 0
        while client < clientCount, teamOrders.botNames.count < Self.maximumOrderedBots {
            defer { client += 1 }
            let player = information(Self.playersString + client)
            let playerTeam = UInt8(Team.spectator.rawValue)
            if client == clientNumber { continue }
            guard NativeGame.value(of: "skill", in: player).bytecodeInteger != 0 else { continue }
            guard NativeGame.value(of: "t", in: player).gameBytes.first ?? 0 == playerTeam else { continue }
            let name = String(gameBytes: Array(NativeGame.value(of: "n", in: player).gameBytes.prefix(15)))
            teamOrders.botNames.append(name.withoutColourCodes)
        }
    }

    /// Shows the bots or an order list in the menu's list, whose height follows its lines
    /// (`UI_TeamOrdersMenu_SetList`, `ui_teamorders.c`).
    ///
    /// The chosen line stays where it was, as in id.
    ///
    /// - Parameters:
    ///   - shown: What the list shows.
    ///   - list: The list item.
    private func setOrdersList(_ shown: TeamOrdersList, of list: inout MenuItem) {
        list.identifier = shown.rawValue
        list.list.names = shown.titles ?? teamOrders.botNames
        list.list.count = Int32(list.list.names.count)
        list.bottom = list.top + list.list.count * NativeClientGame.proportionalHeight
    }

    /// Chooses the line under a click, or moves the chosen line round on the up and down arrows, when the list
    /// has the cursor; otherwise, handles the key as any menu does (`UI_TeamOrdersMenu_Key`, `ui_teamorders.c`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when choosing a line fails.
    mutating func teamOrdersKey(_ key: Int32) throws(EngineError) -> Int32 {
        let index = Self.teamOrdersListIndex
        guard itemAtCursor(of: .teamOrders) == index, var list = item(.teamOrders, index) else {
            return try defaultKey(.teamOrders, key: key)
        }
        switch key {
        case KeyNumber.mouse1:
            guard isCursorIn(x: list.left, y: list.top, width: list.right - list.left, height: list.bottom - list.top)
            else { return media.nullSound }
            list.list.oldValue = list.value
            list.value = (cursorY - list.top) / NativeClientGame.proportionalHeight
            store(list, in: .teamOrders, at: index)
            try teamOrdersListEvent(.activated)
            return media.moveSound
        case KeyNumber.keypadUpArrow, KeyNumber.upArrow:
            list.list.oldValue = list.value
            list.value = list.value == 0 ? list.list.count - 1 : list.value - 1
        case KeyNumber.keypadDownArrow, KeyNumber.downArrow:
            list.list.oldValue = list.value
            list.value = list.value == list.list.count - 1 ? 0 : list.value + 1
        default:
            return try defaultKey(.teamOrders, key: key)
        }
        store(list, in: .teamOrders, at: index)
        return media.moveSound
    }

    /// Draws the list's lines centred, the chosen one yellow and pulsing while the list has the cursor
    /// (`UI_TeamOrdersMenu_ListDraw`, `ui_teamorders.c`).
    ///
    /// - Parameters:
    ///   - list: The list item.
    ///   - hasFocus: Whether the list has the cursor.
    func drawOrdersList(_ list: MenuItem, hasFocus: Bool) {
        var y = list.y
        for (line, title) in list.list.names.enumerated() {
            var style: TextStyle = [.centre, .smallFont]
            var colour = Self.colourOrange
            if line == list.value {
                colour = Self.colourYellow
                if hasFocus { style.insert(.pulse) }
            }
            drawProportionalString(x: 320, y: y, text: title, style: style, colour: colour)
            y += NativeClientGame.proportionalHeight
        }
    }

    /// Shows the orders after a bot is chosen, or sends the chosen order to the team and closes the menu
    /// (`UI_TeamOrdersMenu_ListEvent`, `ui_teamorders.c`).
    ///
    /// - Parameter event: What happened to the list; only choosing a line does anything.
    /// - Throws: `EngineError` when queuing the command or closing the menu fails.
    mutating func teamOrdersListEvent(_ event: MenuEvent) throws(EngineError) {
        guard event == .activated, var list = item(.teamOrders, Self.teamOrdersListIndex) else { return }
        let shown = TeamOrdersList(rawValue: list.identifier) ?? .bots
        let selection = Int(list.value)
        if shown == .bots {
            teamOrders.selectedBot = list.value
            let orders: TeamOrdersList =
                teamOrders.gameType == GameType.captureTheFlag.rawValue ? .captureTheFlagOrders : .teamOrders
            setOrdersList(orders, of: &list)
            store(list, in: .teamOrders, at: Self.teamOrdersListIndex)
            return
        }
        let bot = Int(teamOrders.selectedBot)
        let name = teamOrders.botNames.indices.contains(bot) ? teamOrders.botNames[bot] : ""
        let format = shown.messages.indices.contains(selection) ? shown.messages[selection] : ""
        let message = String(
            gameBytes: Array(QVMFormat.format(format, arguments: [.string(name)]).gameBytes.prefix(255)))
        try services.executeText("say_team \"\(message)\"\n", timing: .append)
        try popMenu()
    }
}
