// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The player model menu's buttons other than the icons, as their `id`s in `ui_playermodel.c`; the icons are 0
/// to 15 (`ID_PLAYERPIC0` to `ID_PLAYERPIC15`).
enum PlayerModelItem: Int32 {
    /// The previous page (`ID_PREVPAGE`).
    case previousPage = 100

    /// The next page (`ID_NEXTPAGE`).
    case nextPage = 101

    /// Back, which keeps the choice (`ID_BACK`).
    case back = 102
}

extension NativeUserInterface {
    /// The icons on a page, four rows of four (`MAX_MODELSPERPAGE`).
    static let modelsPerPage = 16

    /// The place of the first icon's picture; its button follows it, then the next icon's picture.
    static let playerModelFirstIcon = 7

    /// The places of the player's name, the model's name and the skin's name.
    static let playerModelNames = 4

    /// The place of the left arrow; the right arrow follows it.
    static let playerModelLeftArrow = 41

    /// The memory below which the model isn't loaded or drawn (`LOW_MEMORY`).
    static let lowMemory: Int32 = 5 * 1024 * 1024

    /// Opens the player model menu on the page of the current model (`UI_PlayerModelMenu` and
    /// `PlayerModel_MenuInit`, `ui_playermodel.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func playerModelMenu() throws(EngineError) {
        playerModels = PlayerModelMenuState(keepingNamesOf: playerModels)
        try cachePlayerModelMenu()
        menus[.playerModel] = MenuFramework(key: .playerModel, wrapsAround: true, isFullscreen: true)
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "PLAYER MODEL", style: .centre, colour: Self.colourWhite)
        var items = [banner]
        for (name, x, y, width, height) in [
            ("menu/art/frame1_l", 0, 78, 256, 329), ("menu/art/frame1_r", 376, 76, 256, 334),
            ("menu/art/player_models_ports", 50, 59, 274, 274),
        ] as [(String, Int32, Int32, Int32, Int32)] {
            var frame = MenuItem(type: .bitmap, name: name, x: x, y: y)
            frame.flags = [.leftJustify, .inactive]
            frame.bitmap.width = width
            frame.bitmap.height = height
            items.append(frame)
        }
        let state = playerModels
        for (x, y, text) in [(320, 440, state.playerName), (497, 54, state.modelName), (497, 394, state.skinName)]
            as [(Int32, Int32, String)]
        {
            var name = MenuItem(type: .proportionalText, x: x, y: y)
            name.flags = [.centreJustify, .inactive]
            name.text = MenuText(string: text, style: .centre, colour: Self.textNormal)
            items.append(name)
        }
        for icon in 0..<Self.modelsPerPage { items += playerModelIcon(icon) }
        var player = MenuItem(type: .bitmap, x: 400, y: -40)
        player.flags = [.inactive]
        player.ownerDraw = .playerModel
        player.bitmap.width = 32 * 10
        player.bitmap.height = 56 * 10
        var arrows = MenuItem(type: .bitmap, name: "menu/art/gs_arrows_0", x: 125, y: 340)
        arrows.flags = [.inactive]
        arrows.bitmap.width = 128
        arrows.bitmap.height = 32
        items += [player, arrows]
        for (identifier, x, focus) in [(PlayerModelItem.previousPage, 125, "l"), (.nextPage, 125 + 61, "r")] {
            var arrow = MenuItem(type: .bitmap, x: Int32(x), y: 340)
            arrow.flags = [.leftJustify, .pulseIfFocus]
            arrow.callback = .playerModel
            arrow.identifier = identifier.rawValue
            arrow.bitmap.width = 64
            arrow.bitmap.height = 32
            arrow.bitmap.focusPicture = "menu/art/gs_arrows_" + focus
            items.append(arrow)
        }
        items.append(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: PlayerModelItem.back.rawValue,
                callback: .playerModel, onRight: false))
        for item in items { try addItem(item, to: .playerModel) }
        setPlayerModelItems()
        updatePlayerModelGrid()
        try updatePlayerModel()
        try pushMenu(.playerModel)
        let selected = Int(playerModels.selected) % Self.modelsPerPage
        try setCursor(of: .playerModel, to: Self.playerModelFirstIcon + 2 * selected)
    }

    /// Returns an icon's picture and its button, which is larger and set back from it.
    ///
    /// - Parameter icon: The icon's place on the page, 0 to 15.
    /// - Returns: The picture, then the button.
    private func playerModelIcon(_ icon: Int) -> [MenuItem] {
        let x = Int32(50 + (icon % 4) * (64 + 6))
        let y = Int32(59 + (icon / 4) * (64 + 6))
        var picture = MenuItem(type: .bitmap, x: x, y: y)
        picture.flags = [.leftJustify, .inactive]
        picture.bitmap.width = 64
        picture.bitmap.height = 64
        picture.bitmap.focusPicture = "menu/art/opponents_selected"
        picture.bitmap.focusColour = Self.colourRed
        var button = MenuItem(type: .bitmap, x: x - 16, y: y - 16)
        button.flags = [.leftJustify, .noDefaultInitialisation, .pulseIfFocus]
        button.identifier = Int32(icon)
        button.callback = .playerModelIcon
        button.left = x
        button.top = y
        button.right = x + 64
        button.bottom = y + 64
        button.bitmap.width = 128
        button.bitmap.height = 128
        button.bitmap.focusPicture = "menu/art/opponents_select"
        button.bitmap.focusColour = Self.colourRed
        return [picture, button]
    }

    /// Shows the page's icons, marks the chosen one, and offers the arrows that lead to other pages
    /// (`PlayerModel_UpdateGrid`).
    mutating func updatePlayerModelGrid() {
        guard var framework = menus[.playerModel] else { return }
        let state = playerModels
        for icon in 0..<Self.modelsPerPage {
            let picture = Self.playerModelFirstIcon + 2 * icon
            let model = Int(state.page) * Self.modelsPerPage + icon
            if model < state.icons.count {
                framework.items[picture].name = state.icons[model]
                framework.items[picture + 1].flags.remove(.inactive)
            } else {
                framework.items[picture].name = nil
                framework.items[picture + 1].flags.insert(.inactive)
            }
            framework.items[picture].flags.remove(.highlight)
            framework.items[picture].bitmap.shader = 0
            framework.items[picture + 1].flags.insert(.pulseIfFocus)
        }
        if state.selected / Int32(Self.modelsPerPage) == state.page {
            let picture = Self.playerModelFirstIcon + 2 * Int(state.selected % Int32(Self.modelsPerPage))
            framework.items[picture].flags.insert(.highlight)
            framework.items[picture + 1].flags.remove(.pulseIfFocus)
        }
        let left = Self.playerModelLeftArrow
        if state.pageCount > 1 && state.page > 0 {
            framework.items[left].flags.remove(.inactive)
        } else {
            framework.items[left].flags.insert(.inactive)
        }
        if state.pageCount > 1 && state.page < state.pageCount - 1 {
            framework.items[left + 1].flags.remove(.inactive)
        } else {
            framework.items[left + 1].flags.insert(.inactive)
        }
        menus[.playerModel] = framework
    }

    /// Loads the chosen model standing with a machine gun, turned a little to the left (`PlayerModel_UpdateModel`).
    ///
    /// - Throws: `EngineError` when the model can't be loaded.
    mutating func updatePlayerModel() throws(EngineError) {
        var player = PlayerModel()
        try setPlayerModel(&player, to: playerModels.modelSkin)
        setPlayerInformation(
            &player, legsAnimation: Animation.legsIdle.rawValue, torsoAnimation: Animation.torsoStand.rawValue,
            viewAngles: Vector3(0, 180 - 30, 0), moveAngles: Vector3(0, 0, 0), weapon: Weapon.machineGun.rawValue,
            isChatting: false)
        playerModels.player = player
    }

    /// Stores the chosen model as the player's model, head and team models (`PlayerModel_SaveChanges`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    func savePlayerModel() throws(EngineError) {
        for name in ["model", "headmodel", "team_model", "team_headmodel"] {
            try services.setVariable(name, to: playerModels.modelSkin)
        }
    }

    /// Turns the page or goes back keeping the choice (`PlayerModel_MenuEvent`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set or the menu closed.
    mutating func playerModelEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch PlayerModelItem(rawValue: identifier) {
        case .previousPage:
            if playerModels.page > 0 {
                playerModels.page -= 1
                updatePlayerModelGrid()
            }
        case .nextPage:
            if playerModels.page < playerModels.pageCount - 1 {
                playerModels.page += 1
                updatePlayerModelGrid()
            }
        case .back:
            try savePlayerModel()
            try popMenu()
        case nil: break
        }
    }
}
