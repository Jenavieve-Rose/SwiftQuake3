// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The main menu's items, as their `id`s in `ui_menu.c`.
enum MainMenuItem: Int32 {
    /// Single player (`ID_SINGLEPLAYER`).
    case singlePlayer = 10

    /// Multiplayer (`ID_MULTIPLAYER`).
    case multiplayer = 11

    /// Setup (`ID_SETUP`).
    case setup = 12

    /// Demos (`ID_DEMOS`).
    case demos = 13

    /// Cinematics (`ID_CINEMATICS`).
    case cinematics = 14

    /// Team Arena, shown when its folder is a mod (`ID_TEAMARENA`).
    case teamArena = 15

    /// Mods (`ID_MODS`).
    case mods = 16

    /// Exit (`ID_EXIT`).
    case exit = 17
}

extension NativeUserInterface {
    /// The distance from one main-menu item to the next (`MAIN_MENU_VERTICAL_SPACING`).
    static let mainMenuSpacing: Int32 = 34

    /// Opens the main menu, or the CD-key menu while the key is unchecked and wrong, or the last drop's error
    /// (`UI_MainMenu`, `ui_menu.c`).
    ///
    /// The main menu comes up only out of a game, so it stops the server behind the demos. It always becomes the
    /// only menu open.
    ///
    /// ```swift
    /// try mainMenu()   // vmMain's UI_SET_ACTIVE_MENU with UIMENU_MAIN
    /// ```
    ///
    /// - Throws: `EngineError` when a variable or the CD key can't be read or set.
    mutating func mainMenu() throws(EngineError) {
        try services.setVariable("sv_killserver", to: "1")
        if !isDemoVersion, variable(.cdKeyChecked).integer == 0 {
            let key = String(gameBytes: Array(try services.cdKey().gameBytes.prefix(16)))
            if !services.verifyCDKey(key, checksum: nil) {
                try cdKeyMenu()
                return
            }
        }
        mainMenuState = MainMenuState()
        menus[.main] = MenuFramework()
        menus[.errorMessage] = MenuFramework()
        cacheMainMenu()
        mainMenuState.errorMessage = String(
            gameBytes: Array(services.variableText("com_errorMessage").gameBytes.prefix(4095)))
        if !mainMenuState.errorMessage.isEmpty {
            menus[.errorMessage] = MenuFramework(
                draw: .main, key: .errorMessage, wrapsAround: true, isFullscreen: true, showsLogo: true)
            services.keyCatchers = Self.userInterfaceCatcher
            stack = []
            try pushMenu(.errorMessage)
            return
        }
        menus[.main] = MenuFramework(draw: .main, wrapsAround: true, isFullscreen: true, showsLogo: true)
        var entries: [(MainMenuItem, String)] = [
            (.singlePlayer, "SINGLE PLAYER"), (.multiplayer, "MULTIPLAYER"), (.setup, "SETUP"), (.demos, "DEMOS"),
            (.cinematics, "CINEMATICS"),
        ]
        if teamArenaExists() { entries.append((.teamArena, "TEAM ARENA")) }
        entries += [(.mods, "MODS"), (.exit, "EXIT")]
        for (index, (identifier, title)) in entries.enumerated() {
            var item = MenuItem(type: .proportionalText, x: 320, y: 134 + Int32(index) * Self.mainMenuSpacing)
            item.flags = [.centreJustify, .pulseIfFocus]
            item.identifier = identifier.rawValue
            item.callback = .main
            item.text = MenuText(string: title, style: [.centre, .dropShadow], colour: Self.colourRed)
            try addItem(item, to: .main)
        }
        services.keyCatchers = Self.userInterfaceCatcher
        stack = []
        try pushMenu(.main)
    }

    /// Returns `true` if Team Arena is among the mods; otherwise, `false` (`UI_TeamArenaExists`, `ui_menu.c`).
    ///
    /// - Returns: Whether a mod's folder is `missionpack`, in any case.
    func teamArenaExists() -> Bool {
        let names = services.listFiles(in: "$modlist", extension: "", capacity: 2048)
        return stride(from: 0, to: names.count, by: 2).contains { names[$0].matchesIgnoringCase("missionpack") }
    }

    /// Opens what a main-menu item names (`Main_MenuEvent`, `ui_menu.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the menu opened fails or a later chunk ports it.
    mutating func mainMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let item = MainMenuItem(rawValue: identifier) else { return }
        switch item {
        case .singlePlayer: try singlePlayerLevelMenu()
        case .multiplayer: try arenaServersMenu()
        case .setup: try setupMenu()
        case .demos: try demosMenu()
        case .cinematics: try cinematicsMenu()
        case .mods: try modsMenu()
        case .teamArena:
            try services.setVariable("fs_game", to: "missionpack")
            try services.executeText("vid_restart;", timing: .append)
        case .exit: try confirmMenu("EXIT GAME?", drawing: nil, action: .exitGame)
        }
    }

    /// Leaves the error for the main menu, whatever the key (`ErrorMessage_Key`, `ui_menu.c`).
    ///
    /// - Returns: The silent sound, so none plays.
    /// - Throws: `EngineError` when the variable can't be cleared or the main menu fails.
    mutating func errorMessageKey() throws(EngineError) -> Int32 {
        try services.setVariable("com_errorMessage", to: "")
        try mainMenu()
        return media.nullSound
    }

    /// Draws the spinning banner, then the items or the error, then the copyright (`Main_MenuDraw`, `ui_menu.c`).
    ///
    /// The main menu and the error share it.
    ///
    /// - Throws: `EngineError` when an item's drawing fails.
    mutating func drawMainMenu() throws(EngineError) {
        let box = adjustFrom640(x: 0, y: 0, width: 640, height: 120)
        var scene = RenderView()
        scene.flags = RenderViewFlags.noWorldModel
        scene.axis = .identity
        scene.x = Int32(truncating: box.x)
        scene.y = Int32(truncating: box.y)
        scene.width = Int32(truncating: box.width)
        scene.height = Int32(truncating: box.height)
        scene.horizontalFieldOfView = 60
        scene.verticalFieldOfView = 19.6875
        scene.time = realTime
        let origin = Vector3(300, 0, -32)
        services.clearScene()
        let swing = 5 * GameMath.sine(Float(realTime) / 5000)
        var banner = RenderEntity()
        banner.axis = ClientMath.axis(of: Vector3(0, 180 + swing, 0))
        banner.model = mainMenuState.bannerModel
        banner.origin = origin
        banner.lightingOrigin = origin
        banner.effects = RenderFlags.lightingOrigin | RenderFlags.noShadow
        banner.oldOrigin = banner.origin
        services.addEntity(banner)
        services.renderScene(scene)
        if !mainMenuState.errorMessage.isEmpty {
            drawProportionalWrapped(
                x: 320, y: 192, maximumWidth: 600, lineStep: 20, text: mainMenuState.errorMessage,
                style: [.centre, .smallFont, .dropShadow], colour: Self.menuText)
        } else {
            try drawItems(of: .main)
        }
        let colour = SIMD4<Float>(0.5, 0, 0, 1)
        let copyright = "Quake III Arena(c) 1999-2000, Id Software, Inc.  All Rights Reserved"
        if isDemoVersion {
            drawProportionalString(
                x: 320, y: 372, text: "DEMO      FOR MATURE AUDIENCES      DEMO", style: [.centre, .smallFont],
                colour: colour)
            drawString(x: 320, y: 400, text: copyright, style: [.centre, .smallFont], colour: colour)
        } else {
            drawString(x: 320, y: 450, text: copyright, style: [.centre, .smallFont], colour: colour)
        }
    }
}
