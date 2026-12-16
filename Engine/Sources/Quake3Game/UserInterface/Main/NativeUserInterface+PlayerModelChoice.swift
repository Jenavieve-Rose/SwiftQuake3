// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Finds the current model among the icons and shows its page and names (`PlayerModel_SetMenuItems`,
    /// `ui_playermodel.c`).
    ///
    /// The player's name is read to 15 bytes and cleaned, the model to 63.
    mutating func setPlayerModelItems() {
        let name = services.variableText("name").gameBytes.prefix(15)
        playerModels.playerName = String(gameBytes: Array(name)).withoutColourCodes
        playerModels.modelSkin = String(gameBytes: Array(services.variableText("model").gameBytes.prefix(63)))
        for (index, icon) in playerModels.icons.enumerated() {
            guard let parts = Self.modelAndSkin(ofIcon: icon) else { continue }
            if parts.modelSkin.matchesIgnoringCase(playerModels.modelSkin) {
                playerModels.selected = Int32(index)
                playerModels.page = Int32(index / Self.modelsPerPage)
                playerModels.modelName = parts.model
                playerModels.skinName = parts.skin
                break
            }
        }
        showPlayerModelNames()
    }

    /// Splits an icon's path into the model and skin it shows, cutting out its folder and `icon_`.
    ///
    /// The model and skin names, for display, are at most 15 bytes each and in capitals.
    ///
    /// - Parameter icon: The icon's path, `models/players/<model>/icon_<skin>`.
    /// - Returns: The model and skin, `<model>/<skin>`, and the two display names; or `nil` when the path holds
    ///   no `icon_` after `models/players/`.
    static func modelAndSkin(ofIcon icon: String) -> (modelSkin: String, model: String, skin: String)? {
        let bytes = Array(icon.gameBytes.dropFirst("models/players/".utf8.count))
        let marker = Array("icon_".utf8)
        guard bytes.count >= marker.count,
            let start = (0...(bytes.count - marker.count)).first(where: {
                bytes[$0..<$0 + marker.count].elementsEqual(marker)
            })
        else { return nil }
        let folder = bytes[..<start]
        let skin = bytes[(start + 5)...]
        // `maxlen` counts the slash after the folder and the terminator after the skin, capped at 16.
        let model = folder.prefix(max(min(start, 16) - 1, 0)).map(\.uppercasedASCII)
        let skinName = skin.prefix(min(skin.count + 1, 16) - 1).map(\.uppercasedASCII)
        return (String(gameBytes: Array(folder + skin)), String(gameBytes: model), String(gameBytes: skinName))
    }

    /// Puts the three names in their items.
    private mutating func showPlayerModelNames() {
        let names = [playerModels.playerName, playerModels.modelName, playerModels.skinName]
        for (offset, name) in names.enumerated() {
            menus[.playerModel]?.items[Self.playerModelNames + offset].text.string = name
        }
    }

    /// Chooses an icon's model: marks it, shows its names and loads it if there is memory (`PlayerModel_PicEvent`).
    ///
    /// - Parameters:
    ///   - identifier: The icon's button's `id`, its place on the page.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the model can't be loaded.
    mutating func playerModelIconEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, (0..<Int32(Self.modelsPerPage)).contains(identifier) else { return }
        for icon in 0..<Self.modelsPerPage {
            menus[.playerModel]?.items[Self.playerModelFirstIcon + 2 * icon].flags.remove(.highlight)
            menus[.playerModel]?.items[Self.playerModelFirstIcon + 2 * icon + 1].flags.insert(.pulseIfFocus)
        }
        let picture = Self.playerModelFirstIcon + 2 * Int(identifier)
        menus[.playerModel]?.items[picture].flags.insert(.highlight)
        menus[.playerModel]?.items[picture + 1].flags.remove(.pulseIfFocus)
        let model = playerModels.page * Int32(Self.modelsPerPage) + identifier
        guard playerModels.icons.indices.contains(Int(model)),
            let parts = Self.modelAndSkin(ofIcon: playerModels.icons[Int(model)])
        else { return }
        playerModels.modelSkin = parts.modelSkin
        playerModels.modelName = parts.model
        playerModels.skinName = parts.skin
        playerModels.selected = model
        showPlayerModelNames()
        if services.memoryRemaining() > Self.lowMemory { try updatePlayerModel() }
    }

    /// Moves along the icons with the arrows, turning the page at either end; keeps the choice on Escape
    /// (`PlayerModel_MenuKey`).
    ///
    /// The cursor is moved by one place, or by fifteen across a page, which lands on an icon's picture rather
    /// than its button; a picture can't take the cursor, so it stays, as in id's menu.
    ///
    /// - Parameter key: The key.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when a callback or the default handling stops the level.
    mutating func playerModelKey(_ key: Int32) throws(EngineError) -> Int32 {
        let cursor = menus[.playerModel]?.cursor ?? 0
        let icon = item(.playerModel, cursor)?.identifier ?? -1
        let isIcon = (0...15).contains(icon)
        let state = playerModels
        switch key {
        case KeyNumber.keypadLeftArrow, KeyNumber.leftArrow:
            guard isIcon else { break }
            if icon > 0 {
                try setCursor(of: .playerModel, to: cursor - 1)
                return media.moveSound
            } else if state.page > 0 {
                playerModels.page -= 1
                try setCursor(of: .playerModel, to: cursor + 15)
                updatePlayerModelGrid()
                return media.moveSound
            }
            return media.buzzSound
        case KeyNumber.keypadRightArrow, KeyNumber.rightArrow:
            guard isIcon else { break }
            if icon < 15 && state.page * Int32(Self.modelsPerPage) + icon + 1 < Int32(state.icons.count) {
                try setCursor(of: .playerModel, to: cursor + 1)
                return media.moveSound
            } else if icon == 15 && state.page < state.pageCount - 1 {
                playerModels.page += 1
                try setCursor(of: .playerModel, to: cursor - 15)
                updatePlayerModelGrid()
                return media.moveSound
            }
            return media.buzzSound
        case KeyNumber.mouse2, KeyNumber.escape: try savePlayerModel()
        default: break
        }
        return try defaultKey(.playerModel, key: key)
    }

    /// Draws the chosen model, or a warning when memory is low (`PlayerModel_DrawPlayer`).
    ///
    /// - Parameter item: The model's item.
    /// - Throws: `EngineError` when the model can't be drawn.
    mutating func drawPlayerModelChoice(_ item: MenuItem) throws(EngineError) {
        guard services.memoryRemaining() > Self.lowMemory else {
            drawProportionalString(
                x: item.x, y: item.y + item.bitmap.height / 2, text: "LOW MEMORY", style: [], colour: Self.colourRed)
            return
        }
        var player = playerModels.player
        try drawPlayer(
            x: Float(item.x), y: Float(item.y), width: Float(item.bitmap.width), height: Float(item.bitmap.height),
            player: &player, time: realTime / 2)
        playerModels.player = player
    }
}
