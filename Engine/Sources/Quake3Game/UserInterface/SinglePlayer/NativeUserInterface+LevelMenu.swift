// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The single-player level menu's controls, as their `id`s in `ui_splevel.c`.
///
/// The four maps have the `id`s from ``firstMap``, the medals those from ``firstAward``, one for each kind of
/// medal.
///
/// ```swift
/// let control = LevelMenuItem(rawValue: 26)  // .next
/// ```
enum LevelMenuItem: Int32 {
    /// The arrow to the tier before (`ID_LEFTARROW`).
    case leftArrow = 10

    /// The first map's picture (`ID_PICTURE0`).
    case firstMap = 11

    /// The arrow to the next tier (`ID_RIGHTARROW`).
    case rightArrow = 15

    /// The player's picture, which opens the player settings (`ID_PLAYERPIC`).
    case player = 16

    /// The accuracy medal's picture, the first of the six (`ID_AWARD1`).
    case firstAward = 17

    /// Back (`ID_BACK`).
    case back = 23

    /// Reset, which asks to clear the progress (`ID_RESET`).
    case reset = 24

    /// Skirmish, which opens the start-server menu (`ID_CUSTOM`).
    case custom = 25

    /// Fight, which opens the difficulty menu (`ID_NEXT`).
    case next = 26
}

extension NativeUserInterface {
    /// The place of the first map's picture among the level menu's items.
    static let levelMapsIndex = 2

    /// The place of the player's picture among the level menu's items; the medals follow it.
    static let levelPlayerIndex = 7

    /// The top of the medals and the player's picture (`AWARDS_Y`).
    static let levelAwardsY: Int32 = 314 + 26

    /// The sound channel of announcements (`CHAN_ANNOUNCER`).
    static let announcerChannel: Int32 = 7

    /// Opens the level menu over no other menu, as the `levelselect` command does (`UI_SPLevelMenu_f`,
    /// `ui_splevel.c`).
    ///
    /// ```swift
    /// case "levelselect": try singlePlayerLevelMenuCommand()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func singlePlayerLevelMenuCommand() throws(EngineError) {
        services.keyCatchers = Self.userInterfaceCatcher
        stack = []
        try singlePlayerLevelMenu()
    }

    /// Opens the level menu on the tier of the first level not won, or the one last chosen, with the cursor on
    /// Fight (`UI_SPLevelMenu`, `ui_splevel.c`).
    ///
    /// ```swift
    /// case .singlePlayer: try singlePlayerLevelMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func singlePlayerLevelMenu() throws(EngineError) {
        var trainingLevel: Int32 = -2
        levelTiers.trainingTier = -1
        if let training = specialArenaInformation("training") {
            levelTiers.minimumTier = levelTiers.trainingTier
            trainingLevel = (training.value(forKey: "num") ?? "").bytecodeInteger
        } else {
            levelTiers.minimumTier = 0
        }
        levelTiers.finalTier = singlePlayerTierCount
        if specialArenaInformation("final") != nil {
            levelTiers.maximumTier = levelTiers.finalTier
        } else {
            levelTiers.maximumTier = max(levelTiers.finalTier - 1, levelTiers.minimumTier)
        }
        var level = currentGame()
        if level == -1 {
            level = gameInformation.singlePlayerArenaCount - 1
            if levelTiers.maximumTier == levelTiers.finalTier { level += 1 }
        }
        if level == trainingLevel {
            levelTiers.currentSet = -1
            levelTiers.currentGame = 0
        } else {
            levelTiers.currentSet = level / GameInformation.arenasPerTier
            levelTiers.currentGame = level % GameInformation.arenasPerTier
        }
        try initialiseLevelMenu()
        try pushMenu(.singlePlayerLevel)
        try setCursor(of: .singlePlayerLevel, to: Self.levelPlayerIndex + 1 + levelMenu.awardCount + 3)
    }

    /// Builds the level menu: the arrows, the four maps, the player and the medals, then the buttons, and
    /// chooses the tier and level (`UI_SPLevelMenu_Init`, `ui_splevel.c`).
    ///
    /// A skill outside 1 to 5 is set to 2 first.
    ///
    /// - Throws: `EngineError` when a variable or a sound fails.
    private mutating func initialiseLevelMenu() throws(EngineError) {
        let skill = Int32(truncating: services.variableValue("g_spSkill"))
        if skill < 1 || skill > 5 { try services.setVariable("g_spSkill", to: "2") }
        levelMenu = LevelMenuState()
        isLevelMenuReinitialised = false
        menus[.singlePlayerLevel] = MenuFramework(draw: .singlePlayerLevel, wrapsAround: true, isFullscreen: true)
        try cacheSinglePlayerLevelMenu()
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "CHOOSE LEVEL", style: .centre, colour: Self.colourRed)
        var items = [banner, levelArrow(.leftArrow, x: 18, width: 16)]
        for (slot, x) in [Int32(46), 186, 326, 466].enumerated() {
            var map = MenuItem(type: .bitmap, name: "", x: x, y: 64)
            map.flags = .leftJustify
            map.identifier = LevelMenuItem.firstMap.rawValue + Int32(slot)
            map.callback = .singlePlayerLevel
            map.bitmap.width = 128
            map.bitmap.height = 96
            items.append(map)
        }
        levelMenu.playerModel = String(gameBytes: Array(services.variableText("model").gameBytes.prefix(63)))
        levelMenu.playerPicture = playerIcon(levelMenu.playerModel)
        var player = MenuItem(type: .bitmap, name: levelMenu.playerPicture, x: 288, y: Self.levelAwardsY)
        player.flags = [.leftJustify, .mouseOnly]
        player.identifier = LevelMenuItem.player.rawValue
        player.callback = .singlePlayerLevel
        player.bitmap.width = 64
        player.bitmap.height = 64
        items += [levelArrow(.rightArrow, x: 606, width: -16), player]
        for award in 0..<6 { levelMenu.awardLevels[award] = awardLevel(Int32(award)) }
        levelMenu.awardLevels[4] = 100 * (levelMenu.awardLevels[4] / 100)
        for (award, level) in levelMenu.awardLevels.enumerated() where level != 0 {
            let count = Int32(levelMenu.awardCount)
            let x = count & 1 != 0 ? 224 - (count - 1) / 2 * (48 + 16) : 368 + count / 2 * (48 + 16)
            var medal = MenuItem(type: .bitmap, name: MenuArt.medals[award], x: x, y: Self.levelAwardsY)
            medal.flags = [.leftJustify, .silent, .mouseOnly]
            medal.identifier = LevelMenuItem.firstAward.rawValue + Int32(award)
            medal.callback = .singlePlayerLevel
            medal.bitmap.width = 48
            medal.bitmap.height = 48
            items.append(medal)
            levelMenu.awardCount += 1
        }
        items += levelButtons()
        for (index, item) in items.enumerated() {
            try addItem(item, to: .singlePlayerLevel)
            if index == Self.levelMapsIndex + 3 {
                for slot in 0..<4 { menus[.singlePlayerLevel]?.items[Self.levelMapsIndex + slot].bottom += 18 }
            }
        }
        let selection = String(gameBytes: Array(services.variableText("ui_spSelection").gameBytes.prefix(63)))
        if selection.isEmpty {
            levelTiers.selectedSet = levelTiers.currentSet
            levelTiers.selectedArena = levelTiers.currentGame
        } else {
            let number = selection.bytecodeInteger
            levelTiers.selectedSet = number / GameInformation.arenasPerTier
            levelTiers.selectedArena = number % GameInformation.arenasPerTier
        }
        try setLevelMenuItems()
    }

    /// Returns one of the arrows beside the maps, the right one mirrored by its negative width.
    ///
    /// - Parameters:
    ///   - control: Which arrow.
    ///   - x: Its left.
    ///   - width: Its width; negative draws the picture mirrored.
    /// - Returns: The item.
    private func levelArrow(_ control: LevelMenuItem, x: Int32, width: Int32) -> MenuItem {
        var arrow = MenuItem(type: .bitmap, name: "menu/art/narrow_0", x: x, y: 64)
        arrow.flags = [.leftJustify, .pulseIfFocus]
        arrow.identifier = control.rawValue
        arrow.callback = .singlePlayerLevel
        arrow.bitmap.width = width
        arrow.bitmap.height = 114
        arrow.bitmap.focusPicture = "menu/art/narrow_1"
        return arrow
    }

    /// Returns the bottom row: Back, Reset, Skirmish and Fight, then the blank item that covers the screen.
    ///
    /// - Returns: The items, in the order id adds them.
    private func levelButtons() -> [MenuItem] {
        var items: [MenuItem] = []
        for (control, art, x) in [
            (LevelMenuItem.back, "back", Int32(0)), (.reset, "reset", 170), (.custom, "skirmish", 342),
            (.next, "fight", 640),
        ] {
            var item = MenuItem(type: .bitmap, name: "menu/art/\(art)_0", x: x, y: 480 - 64)
            item.flags = [control == .next ? .rightJustify : .leftJustify, .pulseIfFocus]
            item.identifier = control.rawValue
            item.callback = .singlePlayerLevel
            item.bitmap.width = 128
            item.bitmap.height = 64
            item.bitmap.focusPicture = "menu/art/\(art)_1"
            items.append(item)
        }
        var blank = MenuItem(type: .bitmap, x: 0, y: 0)
        blank.flags = [.leftJustify, .mouseOnly, .silent]
        blank.bitmap.width = 640
        blank.bitmap.height = 480
        return items + [blank]
    }

    /// Turns the tier, chooses a level, opens the player settings, the reset question, the start-server menu or
    /// the difficulty menu, plays a medal's sound, or closes the menu (the events of `ui_splevel.c`).
    ///
    /// A locked tier can't be played, and the training and final tiers' one level is always the one chosen.
    ///
    /// - Parameters:
    ///   - identifier: The control's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a menu, a sound or a variable fails.
    mutating func singlePlayerLevelEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        let firstMap = LevelMenuItem.firstMap.rawValue
        let firstAward = LevelMenuItem.firstAward.rawValue
        switch identifier {
        case firstMap..<(firstMap + 4): try chooseLevel(identifier - firstMap)
        case firstAward..<(firstAward + 6):
            try services.startLocalSound(
                levelMenu.awardSounds[Int(identifier - firstAward)], channel: Self.announcerChannel)
        default: break
        }
        let tiers = levelTiers
        switch LevelMenuItem(rawValue: identifier) {
        case .leftArrow where tiers.selectedSet != tiers.minimumTier:
            levelTiers.selectedSet -= 1
            try setLevelMenuItems()
        case .rightArrow where tiers.selectedSet != tiers.maximumTier:
            levelTiers.selectedSet += 1
            try setLevelMenuItems()
        case .player: try playerSettingsMenu()
        case .next where tiers.selectedSet <= tiers.currentSet:
            if tiers.selectedArena == -1 { levelTiers.selectedArena = 0 }
            try singlePlayerSkillMenu(levelMenu.selectedArena)
        case .back:
            if tiers.selectedArena == -1 { levelTiers.selectedArena = 0 }
            try popMenu()
        case .custom: try startServerMenu(isMultiplayer: false)
        case .reset: try confirmMenu("RESET GAME?", drawing: .resetGameWarning, action: .resetGame)
        default: break
        }
    }

    /// Chooses a level of an ordinary tier and shows its opponents (`UI_SPLevelMenu_LevelEvent`,
    /// `ui_splevel.c`).
    ///
    /// - Parameter slot: The level's place in the tier, 0 to 3.
    /// - Throws: `EngineError` when the variable can't be set.
    private mutating func chooseLevel(_ slot: Int32) throws(EngineError) {
        let tiers = levelTiers
        guard tiers.selectedSet != tiers.trainingTier, tiers.selectedSet != tiers.finalTier else { return }
        levelTiers.selectedArena = slot
        let level = tiers.selectedSet * GameInformation.arenasPerTier + slot
        levelMenu.selectedArena = arenaInformation(number: level)
        setLevelBots()
        try services.setVariableValue("ui_spSelection", to: Float(level))
    }
}
