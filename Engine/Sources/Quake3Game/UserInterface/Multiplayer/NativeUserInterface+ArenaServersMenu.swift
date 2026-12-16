// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The server browser's controls, as their `id`s in `ui_servers2.c`.
///
/// ```swift
/// let control = ArenaServersMenuItem(rawValue: 19)  // .refresh
/// ```
enum ArenaServersMenuItem: Int32 {
    /// The source spin control (`ID_MASTER`).
    case master = 10

    /// The game type spin control (`ID_GAMETYPE`).
    case gameType = 11

    /// The sort spin control (`ID_SORTKEY`).
    case sortKey = 12

    /// The radio button that shows full servers (`ID_SHOW_FULL`).
    case showFull = 13

    /// The radio button that shows empty servers (`ID_SHOW_EMPTY`).
    case showEmpty = 14

    /// The list of servers (`ID_LIST`).
    case list = 15

    /// The up arrow (`ID_SCROLL_UP`).
    case scrollUp = 16

    /// The down arrow (`ID_SCROLL_DOWN`).
    case scrollDown = 17

    /// Back (`ID_BACK`).
    case back = 18

    /// Refresh (`ID_REFRESH`).
    case refresh = 19

    /// Specify (`ID_SPECIFY`).
    case specify = 20

    /// Create (`ID_CREATE`).
    case create = 21

    /// Fight, which connects (`ID_CONNECT`).
    case connect = 22

    /// Delete, which removes a favourite (`ID_REMOVE`).
    case remove = 23

    /// The PunkBuster spin control (`ID_PUNKBUSTER`).
    case punkBuster = 24
}

extension NativeUserInterface {
    /// The PunkBuster spin control's choices (`punkbuster_items`).
    static let punkBusterChoices = ["Disabled", "Enabled"]

    /// Opens the server browser on the source `ui_browserMaster` names (`UI_ArenaServersMenu` and
    /// `ArenaServers_MenuInit`, `ui_servers2.c`).
    ///
    /// The filters and the sort come from their `ui_browser` variables; a source without servers starts a
    /// refresh at once.
    ///
    /// ```swift
    /// try arenaServersMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened or the refresh's command fails.
    mutating func arenaServersMenu() throws(EngineError) {
        arenaServers = ArenaServersState()
        registerPictures(MenuArt.arenaServers)
        menus[.arenaServers] = MenuFramework(
            draw: .arenaServers, key: .arenaServers, wrapsAround: true, isFullscreen: true)
        for item in arenaServersItems() { try addItem(item, to: .arenaServers) }
        loadFavourites()
        serverLists.serverType = min(max(variable(.browserMaster).integer, 0), 3)
        serverLists.gameType = min(max(variable(.browserGameType).integer, 0), 4)
        serverLists.sortKey = min(max(variable(.browserSortKey).integer, 0), 4)
        serverLists.showsFull = min(max(variable(.browserShowsFull).integer, 0), 1)
        serverLists.showsEmpty = min(max(variable(.browserShowsEmpty).integer, 0), 1)
        let punkBuster = Int32(truncating: min(max(services.variableValue("cl_punkbuster"), 0), 1))
        let values: [(ArenaServersPlace, Int32)] = [
            (.master, serverLists.serverType >= 1 ? serverLists.serverType - 1 : serverLists.serverType),
            (.gameType, serverLists.gameType), (.sortKey, serverLists.sortKey), (.showFull, serverLists.showsFull),
            (.showEmpty, serverLists.showsEmpty), (.punkBuster, punkBuster),
        ]
        for (place, value) in values { menus[.arenaServers]?.items[place.rawValue].value = value }
        let type = serverLists.serverType
        serverLists.serverType = -1
        try setServerSource(type)
        _ = try services.registerVariable(named: "debug_protocol", defaultValue: "", flags: [])
        try pushMenu(.arenaServers)
    }

    /// Returns the browser's items in the order of ``ArenaServersPlace``.
    ///
    /// - Returns: The items.
    private func arenaServersItems() -> [MenuItem] {
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.flags = .centreJustify
        banner.text = MenuText(string: "ARENA SERVERS", style: .centre, colour: Self.colourWhite)
        var items = [banner]
        let choices: [(ArenaServersMenuItem, String, [String]?)] = [
            (.master, "Servers:", ["Local", "Internet", "Favorites"]),
            (.gameType, "Game Type:", ["All", "Free For All", "Team Deathmatch", "Tournament", "Capture the Flag"]),
            (.sortKey, "Sort By:", ["Server Name", "Map Name", "Open Player Spots", "Game Type", "Ping Time"]),
            (.showFull, "Show Full:", nil), (.showEmpty, "Show Empty:", nil),
        ]
        for (line, (identifier, name, names)) in choices.enumerated() {
            var item = MenuItem(
                type: names == nil ? .radioButton : .spinControl, name: name, x: 320, y: 80 + Int32(line) * 16)
            item.flags = [.pulseIfFocus, .smallFont]
            item.callback = .arenaServers
            item.identifier = identifier.rawValue
            item.list.names = names ?? []
            items.append(item)
        }
        var picture = MenuItem(type: .bitmap, x: 72, y: 80)
        picture.flags = [.leftJustify, .inactive]
        picture.bitmap.width = 128
        picture.bitmap.height = 96
        picture.bitmap.errorPicture = "menu/art/unknownmap"
        var list = MenuItem(type: .scrollList, x: 72, y: 80 + 7 * 16)
        list.flags = .highlightIfFocus
        list.identifier = ArenaServersMenuItem.list.rawValue
        list.callback = .arenaServers
        list.list.width = 68
        list.list.height = 11
        list.list.names = arenaServers.lines
        items += [picture, list]
        for (y, colour) in [(Int32(376), Self.menuText), (392, Self.textNormal)] {
            var line = MenuItem(type: .text, x: 320, y: y)
            line.text = MenuText(string: "", style: [.centre, .smallFont], colour: colour)
            items.append(line)
        }
        var arrows = MenuItem(type: .bitmap, name: "menu/art/arrows_vert_0", x: 512 + 48, y: 240 - 64 + 16)
        arrows.flags = [.leftJustify, .inactive]
        arrows.callback = .arenaServers
        arrows.bitmap.width = 64
        arrows.bitmap.height = 128
        items.append(arrows)
        for (identifier, focus, y) in [
            (ArenaServersMenuItem.scrollUp, "menu/art/arrows_vert_top", Int32(240 - 64 + 16)),
            (.scrollDown, "menu/art/arrows_vert_bot", 240 + 16),
        ] {
            var arrow = MenuItem(type: .bitmap, x: 512 + 48, y: y)
            arrow.flags = [.leftJustify, .pulseIfFocus, .mouseOnly]
            arrow.callback = .arenaServers
            arrow.identifier = identifier.rawValue
            arrow.bitmap.width = 64
            arrow.bitmap.height = 64
            arrow.bitmap.focusPicture = focus
            items.append(arrow)
        }
        var remove = browserButton("delete", identifier: .remove, x: 450, y: 86)
        remove.bitmap.width = 96
        remove.bitmap.height = 48
        items.append(remove)
        for (name, identifier, x) in [
            ("back", ArenaServersMenuItem.back, Int32(0)), ("specify", .specify, 128), ("refresh", .refresh, 256),
            ("create", .create, 384),
        ] {
            items.append(browserButton(name, identifier: identifier, x: x, y: 480 - 64))
        }
        var go = browserButton("fight", identifier: .connect, x: 640, y: 480 - 64)
        go.flags = [.rightJustify, .pulseIfFocus]
        items.append(go)
        var punkBuster = MenuItem(type: .spinControl, name: "Punkbuster:", x: 480 + 32, y: 144)
        punkBuster.flags = [.pulseIfFocus, .smallFont]
        punkBuster.callback = .arenaServers
        punkBuster.identifier = ArenaServersMenuItem.punkBuster.rawValue
        punkBuster.list.names = Self.punkBusterChoices
        var logo = MenuItem(type: .bitmap, name: "menu/art/pblogo", x: 526, y: 176)
        logo.flags = [.leftJustify, .inactive]
        logo.bitmap.width = 32
        logo.bitmap.height = 16
        logo.bitmap.errorPicture = "menu/art/unknownmap"
        return items + [punkBuster, logo]
    }

    /// Returns one of the browser's 128 by 64 buttons from its left, named by its art without `_0` or `_1`.
    ///
    /// - Parameters:
    ///   - art: The art's name in `menu/art`, such as `back`.
    ///   - identifier: The button's `id`.
    ///   - x: Its left, in the layout.
    ///   - y: Its top, in the layout.
    /// - Returns: The item.
    private func browserButton(_ art: String, identifier: ArenaServersMenuItem, x: Int32, y: Int32) -> MenuItem {
        var item = MenuItem(type: .bitmap, name: "menu/art/\(art)_0", x: x, y: y)
        item.flags = [.leftJustify, .pulseIfFocus]
        item.callback = .arenaServers
        item.identifier = identifier.rawValue
        item.bitmap.width = 128
        item.bitmap.height = 64
        item.bitmap.focusPicture = "menu/art/\(art)_1"
        return item
    }
}
