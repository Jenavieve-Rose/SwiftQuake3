// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The player settings menu's items, as their `id`s in `ui_playersettings.c`.
enum PlayerSettingsItem: Int32 {
    /// The handicap; it has no callback, so its case never runs (`ID_HANDICAP`).
    case handicap = 11

    /// The effects colour (`ID_EFFECTS`).
    case effects = 12

    /// Back, which saves (`ID_BACK`).
    case back = 13

    /// The model choice, which saves first (`ID_MODEL`).
    case model = 14
}

extension NativeUserInterface {
    /// The effects colours' places in the menu for each `color1` from 1 to 7 (`gamecodetoui`).
    static let effectsFromGameCode: [Int32] = [4, 2, 3, 0, 5, 1, 6]

    /// The `color1` for each effects colour of the menu (`uitogamecode`).
    static let gameCodeFromEffects: [Int32] = [4, 6, 2, 3, 1, 5, 7]

    /// The handicaps the spin control shows, from none to 5 (`handicap_items`).
    static let handicaps = ["None"] + stride(from: 95, through: 5, by: -5).map { String($0) }

    /// The player's name among the menu's items, after the banner and the frames; the handicap, effects, model,
    /// back, the player and a screen-wide item that only the mouse reaches follow.
    static let playerSettingsName = 3

    /// The handicap among the menu's items.
    static let playerSettingsHandicap = 4

    /// The effects colour among the menu's items.
    static let playerSettingsEffects = 5

    /// Opens the player settings (`UI_PlayerSettingsMenu` and `PlayerSettings_MenuInit`,
    /// `ui_playersettings.c`).
    ///
    /// - Throws: `EngineError` when the menu or the player model can't be loaded.
    mutating func playerSettingsMenu() throws(EngineError) {
        playerSettings = PlayerSettingsState()
        cachePlayerSettingsMenu()
        menus[.playerSettings] = MenuFramework(key: .playerSettings, wrapsAround: true, isFullscreen: true)
        for item in titleAndFrames("PLAYER SETTINGS", flags: .leftJustify) { try addItem(item, to: .playerSettings) }
        let height = NativeClientGame.proportionalHeight
        var name = settingsLine(type: .field, identifier: 0, ownerDraw: .playerName, y: 144)
        name.field.widthInCharacters = 20
        name.field.maximumCharacters = 20
        var handicap = settingsLine(
            type: .spinControl, identifier: PlayerSettingsItem.handicap.rawValue, ownerDraw: .handicap,
            y: 144 + 3 * height)
        handicap.list.count = 20
        var effects = settingsLine(
            type: .spinControl, identifier: PlayerSettingsItem.effects.rawValue, ownerDraw: .effects,
            y: 144 + 6 * height)
        effects.list.count = 7
        let model = button(
            "menu/art/model_0", focus: "menu/art/model_1", identifier: PlayerSettingsItem.model.rawValue,
            callback: .playerSettings, onRight: true)
        var player = MenuItem(type: .bitmap, x: 400, y: -40)
        player.flags = .inactive
        player.ownerDraw = .player
        player.bitmap.width = 32 * 10
        player.bitmap.height = 56 * 10
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: PlayerSettingsItem.back.rawValue,
            callback: .playerSettings, onRight: false)
        var blank = MenuItem(type: .bitmap, x: 0, y: 0)
        blank.flags = [.leftJustify, .mouseOnly, .silent]
        blank.bitmap.width = 640
        blank.bitmap.height = 480
        for item in [name, handicap, effects, model, back, player, blank] { try addItem(item, to: .playerSettings) }
        try setPlayerSettingsItems()
        try pushMenu(.playerSettings)
    }

    /// Returns one of the three lines the menu draws itself: 200 wide and two lines high, from 192 across.
    ///
    /// - Parameters:
    ///   - type: The widget.
    ///   - identifier: Its `id`.
    ///   - ownerDraw: Its drawing.
    ///   - y: Its top.
    /// - Returns: The item, which keeps these bounds.
    private func settingsLine(type: MenuItemType, identifier: Int32, ownerDraw: MenuOwnerDraw, y: Int32) -> MenuItem {
        var item = MenuItem(type: type, x: 192, y: y)
        item.flags = .noDefaultInitialisation
        item.identifier = identifier
        item.ownerDraw = ownerDraw
        item.left = 192 - 8
        item.top = y - 8
        item.right = 192 + 200
        item.bottom = y + 2 * NativeClientGame.proportionalHeight
        return item
    }

    /// Fills the items from the variables and loads the model (`PlayerSettings_SetMenuItems`,
    /// `ui_playersettings.c`).
    ///
    /// - Throws: `EngineError` when the model's files are damaged.
    private mutating func setPlayerSettingsItems() throws(EngineError) {
        let name = variableText("name")
        menus[.playerSettings]?.items[Self.playerSettingsName].field.text = name
        var colour = Int32(truncating: services.variableValue("color1") - 1)
        if colour < 0 || colour > 6 { colour = 6 }
        menus[.playerSettings]?.items[Self.playerSettingsEffects].value = Self.effectsFromGameCode[Int(colour)]
        var player = PlayerModel()
        try setPlayerModel(&player, to: variableText("model"))
        setPlayerInformation(
            &player, legsAnimation: Animation.legsIdle.rawValue, torsoAnimation: Animation.torsoStand.rawValue,
            viewAngles: Vector3(0, 180 - 30, 0), moveAngles: Vector3(0, 0, 0), weapon: Weapon.machineGun.rawValue,
            isChatting: false)
        playerSettings.player = player
        let handicap = Int32(truncating: min(max(services.variableValue("handicap"), 5), 100))
        menus[.playerSettings]?.items[Self.playerSettingsHandicap].value = 20 - handicap / 5
    }

    /// Stores the name, handicap and effects colour in their variables (`PlayerSettings_SaveChanges`,
    /// `ui_playersettings.c`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    private func savePlayerSettings() throws(EngineError) {
        guard let items = menus[.playerSettings]?.items else { return }
        try services.setVariable("name", to: items[Self.playerSettingsName].field.text)
        try services.setVariableValue("handicap", to: Float(100 - items[Self.playerSettingsHandicap].value * 5))
        let effects = Int(items[Self.playerSettingsEffects].value)
        try services.setVariableValue("color1", to: Float(Self.gameCodeFromEffects[effects]))
    }

    /// Saves the settings when the menu is left by Escape or the right button, then handles the key as any menu
    /// does (`PlayerSettings_MenuKey`, `ui_playersettings.c`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when saving or the key's work fails.
    mutating func playerSettingsKey(_ key: Int32) throws(EngineError) -> Int32 {
        if key == KeyNumber.mouse2 || key == KeyNumber.escape { try savePlayerSettings() }
        return try defaultKey(.playerSettings, key: key)
    }

    /// Saves and opens the model choice or closes the menu (`PlayerSettings_MenuEvent`, `ui_playersettings.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when saving or the menu opened fails.
    mutating func playerSettingsEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch PlayerSettingsItem(rawValue: identifier) {
        case .handicap:
            let handicap = menus[.playerSettings]?.items[Self.playerSettingsHandicap].value ?? 0
            try services.setVariable("handicap", to: String(100 - 25 * handicap))
        case .model:
            try savePlayerSettings()
            try playerModelMenu()
        case .back:
            try savePlayerSettings()
            try popMenu()
        case .effects, nil: break
        }
    }
}
