// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The server options menu's controls with a callback, as their `id`s in `ui_startserver.c`.
///
/// Each slot's name has its slot's number as its `id`, handled apart.
///
/// ```swift
/// let control = ServerOptionsMenuItem(rawValue: 23)  // .go
/// ```
enum ServerOptionsMenuItem: Int32 {
    /// Next, which the menu hides (`ID_STARTSERVERNEXT`).
    case next = 18

    /// A slot's type spin control (`ID_PLAYER_TYPE`).
    case playerType = 20

    /// The maximum clients, which the menu no longer has (`ID_MAXCLIENTS`).
    case maximumClients = 21

    /// The dedicated spin control (`ID_DEDICATED`).
    case dedicated = 22

    /// Fight, which starts the server (`ID_GO`).
    case go = 23

    /// Back (`ID_BACK`).
    case back = 24
}

extension NativeUserInterface {
    /// The number of player slots (`PLAYER_SLOTS`).
    static let playerSlots = 12

    /// The left of the server options menu's right column (`OPTIONS_X`).
    static let serverOptionsX: Int32 = 456

    /// The server options menu's game type names, by game type (`gametype_items` through `gametype_remap2`).
    static let serverOptionsGameTypeNames = [
        "Free For All", "Tournament", "Free For All", "Team Deathmatch",
        "Capture the Flag",
    ]

    /// Opens the options of the server about to start: limits, purity, the slots' players and bots
    /// (`UI_ServerOptionsMenu` and `ServerOptions_MenuInit`, `ui_startserver.c`).
    ///
    /// The game type comes from `g_gameType`. Team games get team spin controls and friendly fire, capture the
    /// flag a capture limit in place of the frag limit, and multiplayer the dedicated and host name controls.
    ///
    /// ```swift
    /// try serverOptionsMenu(isMultiplayer: startServer.isMultiplayer)
    /// ```
    ///
    /// - Parameter isMultiplayer: Whether the server browser led here.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func serverOptionsMenu(isMultiplayer: Bool) throws(EngineError) {
        serverOptions = ServerOptionsState()
        serverOptions.isMultiplayer = isMultiplayer
        serverOptions.gameType = Int32(truncating: min(max(services.variableValue("g_gameType"), 0), 5))
        let punkBuster = Int32(truncating: min(max(services.variableValue("sv_punkbuster"), 0), 1))
        registerPictures(MenuArt.serverOptions)
        menus[.serverOptions] = MenuFramework(wrapsAround: true, isFullscreen: true)
        let isTeam = serverOptions.gameType >= GameType.team.rawValue
        var items = serverOptionsPictures()
        var botSkill = MenuItem(type: .spinControl, name: "Bot Skill:  ", x: 32 + (12 + 2) * Self.smallWidth, y: 80)
        botSkill.flags = [.pulseIfFocus, .smallFont]
        botSkill.list.names = Self.botSkills
        botSkill.value = 1
        var player0 = MenuItem(type: .text, x: 32 + Self.smallWidth, y: 112)
        player0.flags = .smallFont
        player0.text = MenuText(string: nil, style: .smallFont, colour: Self.colourOrange)
        items += [botSkill, player0]
        var places = ServerOptionsPlaces()
        for slot in 0..<Self.playerSlots {
            let y = 112 + Int32(slot) * (Self.smallHeight + 4)
            if slot != 0 {
                var type = MenuItem(type: .spinControl, x: 32, y: y)
                type.flags = .smallFont
                type.identifier = ServerOptionsMenuItem.playerType.rawValue
                type.callback = .serverOptions
                type.list.names = ["Open", "Bot", "----"]
                places.playerTypes[slot] = items.count
                items.append(type)
            }
            var name = MenuItem(type: .text, x: 96, y: y)
            name.flags = .smallFont
            name.callback = .serverOptionsPlayerName
            name.identifier = Int32(slot)
            name.ownerDraw = .serverOptionsPlayerName
            name.text = MenuText(string: "", style: .smallFont, colour: Self.colourOrange)
            (name.top, name.bottom) = (y, y + Self.smallHeight)
            (name.left, name.right) = (96 - Self.smallHeight / 2, 96 + 16 * Self.smallWidth)
            places.playerNames[slot] = items.count
            items.append(name)
            if isTeam {
                var team = MenuItem(type: .spinControl, x: 240, y: y)
                team.flags = .smallFont
                team.list.names = ["Blue", "Red"]
                places.playerTeams[slot] = items.count
                items.append(team)
            }
        }
        items += serverOptionsColumn(isTeam: isTeam, places: &places)
        items[places.punkBuster].value = punkBuster
        serverOptions.places = places
        for item in items { try addItem(item, to: .serverOptions) }
        setServerOptionsItems()
        try pushMenu(.serverOptions)
    }

    /// Returns the banner, the level shot and the frame round it.
    ///
    /// - Returns: The items.
    private func serverOptionsPictures() -> [MenuItem] {
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "GAME SERVER", style: .centre, colour: Self.colourWhite)
        var picture = MenuItem(type: .bitmap, x: 352, y: 80)
        picture.flags = [.leftJustify, .inactive]
        picture.bitmap.width = 160
        picture.bitmap.height = 120
        picture.bitmap.errorPicture = "menu/art/unknownmap"
        picture.ownerDraw = .serverOptionsLevelshot
        var frame = MenuItem(type: .bitmap, x: 352 - 38, y: 80 - 40)
        frame.flags = [.leftJustify, .inactive, .highlight]
        frame.bitmap.width = 320
        frame.bitmap.height = 320
        frame.bitmap.focusPicture = "menu/art/maps_select"
        return [banner, picture, frame]
    }

    /// Returns the right column's limits and switches and the bottom row's buttons, in the order id adds them,
    /// recording where they go.
    ///
    /// - Parameters:
    ///   - isTeam: Whether the game type is a team game.
    ///   - places: The places, which gain the column's; the first item goes after those already placed.
    /// - Returns: The items.
    private func serverOptionsColumn(isTeam: Bool, places: inout ServerOptionsPlaces) -> [MenuItem] {
        let isCapture = serverOptions.gameType == GameType.captureTheFlag.rawValue
        let start = places.playerNames[Self.playerSlots - 1] + (isTeam ? 2 : 1)
        var items: [MenuItem] = []
        var y: Int32 = 272
        func control(_ type: MenuItemType, _ name: String, flags: MenuItemFlags) -> MenuItem {
            var item = MenuItem(type: type, name: name, x: Self.serverOptionsX, y: y)
            item.flags = flags
            y += Self.bigSize + 2
            return item
        }
        func add(_ item: MenuItem) -> Int {
            items.append(item)
            return start + items.count - 1
        }
        var limit = control(
            .field, isCapture ? "Capture Limit:" : "Frag Limit:", flags: [.numbersOnly, .pulseIfFocus, .smallFont])
        limit.statusBar = .serverOptions
        limit.field.widthInCharacters = 3
        limit.field.maximumCharacters = 3
        var time = control(.field, "Time Limit:", flags: [.numbersOnly, .pulseIfFocus, .smallFont])
        time.statusBar = .serverOptions
        time.field.widthInCharacters = 3
        time.field.maximumCharacters = 3
        let friendlyFire = isTeam ? control(.radioButton, "Friendly Fire:", flags: [.pulseIfFocus, .smallFont]) : nil
        let pure = control(.radioButton, "Pure Server:", flags: [.pulseIfFocus, .smallFont])
        var dedicated: MenuItem?
        var hostName: MenuItem?
        if serverOptions.isMultiplayer {
            var item = control(.spinControl, "Dedicated:", flags: [.pulseIfFocus, .smallFont])
            item.identifier = ServerOptionsMenuItem.dedicated.rawValue
            item.callback = .serverOptions
            item.list.names = ["No", "LAN", "Internet"]
            dedicated = item
            var field = control(.field, "Hostname:", flags: .smallFont)
            field.field.widthInCharacters = 18
            field.field.maximumCharacters = 64
            hostName = field
        }
        var punkBuster = control(.spinControl, "Punkbuster:", flags: [.pulseIfFocus, .smallFont])
        punkBuster.list.names = Self.punkBusterChoices
        if isCapture { places.flagLimit = add(limit) } else { places.fragLimit = add(limit) }
        places.timeLimit = add(time)
        if let friendlyFire { places.friendlyFire = add(friendlyFire) }
        places.pure = add(pure)
        if let dedicated { places.dedicated = add(dedicated) }
        if let hostName { places.hostName = add(hostName) }
        _ = add(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: ServerOptionsMenuItem.back.rawValue,
                callback: .serverOptions, onRight: false))
        var next = button(
            "menu/art/next_0", focus: "menu/art/next_1", identifier: ServerOptionsMenuItem.next.rawValue,
            callback: .serverOptions, onRight: true)
        next.y = 480 - 64 - 72
        next.flags = [.rightJustify, .pulseIfFocus, .inactive, .grayed, .hidden]
        next.statusBar = .serverOptions
        _ = add(next)
        _ = add(
            button(
                "menu/art/fight_0", focus: "menu/art/fight_1", identifier: ServerOptionsMenuItem.go.rawValue,
                callback: .serverOptions, onRight: true))
        places.punkBuster = add(punkBuster)
        return items
    }
}
