// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The setup menu's items, as their `id`s in `ui_setup.c`.
enum SetupMenuItem: Int32 {
    /// The player's settings (`ID_CUSTOMIZEPLAYER`).
    case player = 10

    /// The controls (`ID_CUSTOMIZECONTROLS`).
    case controls = 11

    /// The graphics options (`ID_SYSTEMCONFIG`).
    case system = 12

    /// The game options (`ID_GAME`).
    case game = 13

    /// The CD key (`ID_CDKEY`).
    case cdKey = 14

    /// Every option back to its default, out of a paused game only (`ID_DEFAULTS`).
    case defaults = 17

    /// Back (`ID_BACK`).
    case back = 18
}

extension NativeUserInterface {
    /// Opens the setup menu (`UI_SetupMenu` and `UI_SetupMenu_Init`, `ui_setup.c`).
    ///
    /// DEFAULTS is left out while a game is paused behind the menu.
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func setupMenu() throws(EngineError) {
        cacheSetupMenu()
        menus[.setup] = MenuFramework(wrapsAround: true, isFullscreen: true)
        for item in titleAndFrames("SETUP") { try addItem(item, to: .setup) }
        var entries: [(SetupMenuItem, String)] = [
            (.player, "PLAYER"), (.controls, "CONTROLS"), (.system, "SYSTEM"), (.game, "GAME OPTIONS"),
            (.cdKey, "CD Key"),
        ]
        if services.variableValue("cl_paused") == 0 { entries.append((.defaults, "DEFAULTS")) }
        for (index, (identifier, title)) in entries.enumerated() {
            var item = MenuItem(type: .proportionalText, x: 320, y: 134 + Int32(index) * 34)
            item.flags = [.centreJustify, .pulseIfFocus]
            item.identifier = identifier.rawValue
            item.callback = .setup
            item.text = MenuText(string: title, style: .centre, colour: Self.colourRed)
            try addItem(item, to: .setup)
        }
        try addItem(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: SetupMenuItem.back.rawValue,
                callback: .setup, onRight: false),
            to: .setup)
        try pushMenu(.setup)
    }

    /// Returns a menu's banner and the two frames either side that the setup menus share.
    ///
    /// - Parameters:
    ///   - title: The banner's text.
    ///   - flags: The frames' flags besides being inactive.
    /// - Returns: The banner, the left frame and the right frame.
    func titleAndFrames(_ title: String, flags: MenuItemFlags = []) -> [MenuItem] {
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: title, style: .centre, colour: Self.colourWhite)
        var left = MenuItem(type: .bitmap, name: "menu/art/frame2_l", x: 0, y: 78)
        left.flags = flags.union(.inactive)
        left.bitmap.width = 256
        left.bitmap.height = 329
        var right = MenuItem(type: .bitmap, name: "menu/art/frame1_r", x: 376, y: 76)
        right.flags = flags.union(.inactive)
        right.bitmap.width = 256
        right.bitmap.height = 334
        return [banner, left, right]
    }

    /// Opens what a setup item names (`UI_SetupMenu_Event`, `ui_setup.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the menu opened fails or is not ported yet.
    mutating func setupMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let item = SetupMenuItem(rawValue: identifier) else { return }
        switch item {
        case .player: try playerSettingsMenu()
        case .controls: try controlsMenu()
        case .system: try graphicsOptionsMenu()
        case .game: try preferencesMenu()
        case .cdKey: try cdKeyMenu()
        case .defaults: try confirmMenu("SET TO DEFAULTS?", drawing: .resetDefaultsWarning, action: .resetDefaults)
        case .back: try popMenu()
        }
    }
}
