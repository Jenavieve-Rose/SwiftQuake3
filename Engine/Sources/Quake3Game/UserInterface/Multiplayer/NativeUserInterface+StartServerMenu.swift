// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The start-server menu's controls, as their `id`s in `ui_startserver.c`.
///
/// The four maps' pictures and buttons have the `id`s from ``pictures``.
///
/// ```swift
/// let control = StartServerMenuItem(rawValue: 16)  // .nextPage
/// ```
enum StartServerMenuItem: Int32 {
    /// The game type spin control (`ID_GAMETYPE`).
    case gameType = 10

    /// The first map's picture and button (`ID_PICTURES`).
    case pictures = 11

    /// The arrow to the page before (`ID_PREVPAGE`).
    case previousPage = 15

    /// The arrow to the next page (`ID_NEXTPAGE`).
    case nextPage = 16

    /// Back (`ID_STARTSERVERBACK`).
    case back = 17

    /// Next, which opens the server options (`ID_STARTSERVERNEXT`).
    case next = 18
}

extension NativeUserInterface {
    /// The maps the start-server menu shows on a page (`MAX_MAPSPERPAGE`).
    static let mapsPerPage = 4

    /// The place of the first map's picture among the start-server menu's items; its button follows, then the
    /// next map's.
    static let startServerPicturesIndex = 4

    /// The place of the map's name among the start-server menu's items.
    static let startServerMapNameIndex = 17

    /// The game types the start-server menu offers, by its spin control's choice (`gametype_remap`).
    static let startServerGameTypes: [GameType] = [.freeForAll, .team, .tournament, .captureTheFlag]

    /// The start-server menu's game type names (`gametype_items`).
    static let startServerGameTypeNames = ["Free For All", "Team Deathmatch", "Tournament", "Capture the Flag"]

    /// Opens the menu that chooses the map and game type of a new server (`UI_StartServerMenu` and
    /// `StartServer_MenuInit`, `ui_startserver.c`).
    ///
    /// ```swift
    /// try startServerMenu(isMultiplayer: true)
    /// ```
    ///
    /// - Parameter isMultiplayer: Whether the server browser opened it, rather than the single-player menu.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func startServerMenu(isMultiplayer: Bool) throws(EngineError) {
        startServer = StartServerState()
        cacheStartServerMenu()
        menus[.startServer] = MenuFramework(wrapsAround: true, isFullscreen: true)
        var gameType = MenuItem(type: .spinControl, name: "Game Type:", x: 320 - 24, y: 368)
        gameType.flags = [.pulseIfFocus, .smallFont]
        gameType.callback = .startServerGameType
        gameType.identifier = StartServerMenuItem.gameType.rawValue
        gameType.list.names = Self.startServerGameTypeNames
        var items = titleAndFrames("GAME SERVER") + [gameType]
        for slot in 0..<Self.mapsPerPage {
            let x = Int32(slot % 2) * (128 + 8) + 188
            let y = Int32(slot / 2) * (128 + 8) + 96
            let identifier = StartServerMenuItem.pictures.rawValue + Int32(slot)
            var picture = MenuItem(type: .bitmap, x: x, y: y)
            picture.flags = [.leftJustify, .inactive]
            picture.identifier = identifier
            picture.bitmap.width = 128
            picture.bitmap.height = 96
            picture.bitmap.focusPicture = "menu/art/maps_selected"
            picture.bitmap.errorPicture = "menu/art/unknownmap"
            picture.ownerDraw = .startServerLevelshot
            var button = MenuItem(type: .bitmap, x: x - 30, y: y - 32)
            button.flags = [.leftJustify, .pulseIfFocus, .noDefaultInitialisation]
            button.identifier = identifier
            button.callback = .startServerMap
            button.bitmap.width = 256
            button.bitmap.height = 248
            (button.left, button.top, button.right, button.bottom) = (x, y, x + 128, y + 128)
            button.bitmap.focusPicture = "menu/art/maps_select"
            items += [picture, button]
        }
        var arrows = MenuItem(type: .bitmap, name: "menu/art/gs_arrows_0", x: 260, y: 400)
        arrows.flags = .inactive
        arrows.bitmap.width = 128
        arrows.bitmap.height = 32
        items.append(arrows)
        for (identifier, focus, x) in [
            (StartServerMenuItem.previousPage, "menu/art/gs_arrows_l", Int32(260)),
            (.nextPage, "menu/art/gs_arrows_r", 321),
        ] {
            var arrow = MenuItem(type: .bitmap, x: x, y: 400)
            arrow.flags = [.leftJustify, .pulseIfFocus]
            arrow.callback = .startServer
            arrow.identifier = identifier.rawValue
            arrow.bitmap.width = 64
            arrow.bitmap.height = 32
            arrow.bitmap.focusPicture = focus
            items.append(arrow)
        }
        items.append(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: StartServerMenuItem.back.rawValue,
                callback: .startServer, onRight: false))
        items.append(
            button(
                "menu/art/next_0", focus: "menu/art/next_1", identifier: StartServerMenuItem.next.rawValue,
                callback: .startServer, onRight: true))
        var mapName = MenuItem(type: .proportionalText, x: 320, y: 440)
        mapName.flags = [.centreJustify, .inactive]
        mapName.text = MenuText(string: "", style: [.centre, .bigFont], colour: Self.textNormal)
        var blank = MenuItem(type: .bitmap, x: 0, y: 0)
        blank.flags = [.leftJustify, .mouseOnly, .silent]
        blank.bitmap.width = 640
        blank.bitmap.height = 480
        for item in items + [mapName, blank] { try addItem(item, to: .startServer) }
        startServerGameTypeEvent(.activated)
        startServer.isMultiplayer = isMultiplayer
        try pushMenu(.startServer)
    }

    /// Returns the game types an arena's `type` key lists, one bit for each (`GametypeBits`,
    /// `ui_startserver.c`).
    ///
    /// The words `ffa`, `tourney`, `single`, `team` and `ctf` count, in any case; the first empty word ends the
    /// list.
    ///
    /// ```swift
    /// NativeUserInterface.gameTypeBits("ffa tourney")  // 3
    /// ```
    ///
    /// - Parameter text: The key's value.
    /// - Returns: The bits.
    static func gameTypeBits(_ text: String) -> Int32 {
        let words: [(String, GameType)] = [
            ("ffa", .freeForAll), ("tourney", .tournament), ("single", .singlePlayer), ("team", .team),
            ("ctf", .captureTheFlag),
        ]
        var tokenizer = ScriptTokenizer(text)
        var bits: Int32 = 0
        while let word = tokenizer.next(allowingLineBreaks: false), !word.isEmpty {
            if let type = words.first(where: { word.matchesIgnoringCase($0.0) })?.1 { bits |= 1 << type.rawValue }
        }
        return bits
    }

    /// Shows the page's maps, highlights the chosen one and names it (`StartServer_Update`,
    /// `ui_startserver.c`).
    mutating func updateStartServer() {
        guard var items = menus[.startServer]?.items, items.count > Self.startServerMapNameIndex else { return }
        let top = Int(startServer.page) * Self.mapsPerPage
        let count = startServer.maps.count
        for slot in 0..<Self.mapsPerPage {
            let picture = Self.startServerPicturesIndex + slot * 2
            items[picture].flags.remove(.highlight)
            items[picture].bitmap.shader = 0
            if top + slot < count {
                items[picture].name = formatted(capacity: 64, "levelshots/%s", .string(startServer.maps[top + slot]))
                items[picture + 1].flags.insert(.pulseIfFocus)
                items[picture + 1].flags.remove(.inactive)
            } else {
                items[picture].name = nil
                items[picture + 1].flags.remove(.pulseIfFocus)
                items[picture + 1].flags.insert(.inactive)
            }
        }
        let next = Self.startServerMapNameIndex - 1
        let name: String
        if count == 0 {
            items[next].flags.insert(.inactive)
            name = "NO MAPS FOUND"
        } else {
            items[next].flags.remove(.inactive)
            let slot = Int(startServer.currentMap) - top
            if (0..<Self.mapsPerPage).contains(slot) {
                items[Self.startServerPicturesIndex + slot * 2].flags.insert(.highlight)
                items[Self.startServerPicturesIndex + slot * 2 + 1].flags.remove(.pulseIfFocus)
            }
            name = startServer.maps[Int(startServer.currentMap)]
        }
        items[Self.startServerMapNameIndex].text.string = String(gameBytes: name.gameBytes.map(\.uppercasedASCII))
        menus[.startServer]?.items = items
    }

    /// Chooses the map whose button was clicked (`StartServer_MapEvent`, `ui_startserver.c`).
    ///
    /// - Parameters:
    ///   - identifier: The button's `id`, from ``StartServerMenuItem/pictures``.
    ///   - event: What happened to it; only choosing it does anything.
    mutating func startServerMapEvent(_ identifier: Int32, event: MenuEvent) {
        guard event == .activated else { return }
        startServer.currentMap =
            startServer.page * Int32(Self.mapsPerPage) + identifier - StartServerMenuItem.pictures.rawValue
        updateStartServer()
    }

    /// Lists the maps of the chosen game type, a free-for-all also taking single-player maps, and goes back to
    /// the first page (`StartServer_GametypeEvent`, `ui_startserver.c`).
    ///
    /// - Parameter event: What happened to the spin control; only choosing does anything.
    mutating func startServerGameTypeEvent(_ event: MenuEvent) {
        guard event == .activated else { return }
        let choice = Int(menus[.startServer]?.items[Self.startServerPicturesIndex - 1].value ?? 0)
        let type = Self.startServerGameTypes[min(max(choice, 0), Self.startServerGameTypes.count - 1)]
        var matching: Int32 = 1 << type.rawValue
        if type == .freeForAll { matching |= 1 << GameType.singlePlayer.rawValue }
        startServer.maps = []
        startServer.mapGameBits = []
        for number in 0..<Int32(gameInformation.arenas.count) {
            let arena = arenaInformation(number: number)
            let bits = Self.gameTypeBits(arena?.value(forKey: "type") ?? "")
            guard bits & matching != 0 else { continue }
            let map = (arena?.value(forKey: "map") ?? "").gameBytes.prefix(15).map(\.uppercasedASCII)
            startServer.maps.append(String(gameBytes: Array(map)))
            startServer.mapGameBits.append(bits)
        }
        let count = Int32(startServer.maps.count)
        startServer.pageCount = (count + Int32(Self.mapsPerPage) - 1) / Int32(Self.mapsPerPage)
        startServer.page = 0
        startServer.currentMap = 0
        updateStartServer()
    }

    /// Turns the page, opens the server options for the chosen game type, or closes the menu
    /// (`StartServer_MenuEvent`, `ui_startserver.c`).
    ///
    /// - Parameters:
    ///   - identifier: The control's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable or a menu fails.
    mutating func startServerEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch StartServerMenuItem(rawValue: identifier) {
        case .previousPage where startServer.page > 0:
            startServer.page -= 1
            updateStartServer()
        case .nextPage where startServer.page < startServer.pageCount - 1:
            startServer.page += 1
            updateStartServer()
        case .next:
            let choice = Int(menus[.startServer]?.items[Self.startServerPicturesIndex - 1].value ?? 0)
            let type = Self.startServerGameTypes[min(max(choice, 0), Self.startServerGameTypes.count - 1)]
            try services.setVariableValue("g_gameType", to: Float(type.rawValue))
            try serverOptionsMenu(isMultiplayer: startServer.isMultiplayer)
        case .back: try popMenu()
        default: break
        }
    }

    /// Draws a map's level shot with its name in a black band below, and the selection frame over the chosen
    /// one (`StartServer_LevelshotDraw`, `ui_startserver.c`).
    ///
    /// - Parameter index: The picture's place among the menu's items.
    mutating func drawStartServerLevelshot(at index: Int) {
        guard var picture = item(.startServer, index), let name = picture.name else { return }
        if picture.bitmap.shader == 0 {
            picture.bitmap.shader = services.registerShaderWithoutMipmaps(name)
            if picture.bitmap.shader == 0, let error = picture.bitmap.errorPicture {
                picture.bitmap.shader = services.registerShaderWithoutMipmaps(error)
            }
        }
        if let focus = picture.bitmap.focusPicture, picture.bitmap.focusShader == 0 {
            picture.bitmap.focusShader = services.registerShaderWithoutMipmaps(focus)
        }
        store(picture, in: .startServer, at: index)
        let (x, y) = (Float(picture.x), Float(picture.y))
        let (width, height) = (Float(picture.bitmap.width), Float(picture.bitmap.height))
        if picture.bitmap.shader != 0 {
            drawHandlePicture(x: x, y: y, width: width, height: height, shader: picture.bitmap.shader)
        }
        fillRectangle(x: x, y: y + height, width: width, height: 28, colour: Self.colourBlack)
        let map =
            Int(startServer.page) * Self.mapsPerPage + Int(picture.identifier - StartServerMenuItem.pictures.rawValue)
        let text = startServer.maps.indices.contains(map) ? startServer.maps[map] : ""
        drawString(
            x: picture.x + picture.bitmap.width / 2, y: picture.y + picture.bitmap.height + 4, text: text,
            style: [.centre, .smallFont], colour: Self.colourOrange)
        if picture.flags.contains(.highlight) {
            drawHandlePicture(x: x, y: y, width: width, height: height + 28, shader: picture.bitmap.focusShader)
        }
    }
}
