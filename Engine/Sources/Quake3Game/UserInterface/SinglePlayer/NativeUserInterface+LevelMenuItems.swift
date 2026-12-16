// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Filling the single-player level menu from the tier shown (`ui_splevel.c`).
extension NativeUserInterface {
    /// Shows the tier's levels, chooses one unless the tier is locked, shows or hides the arrows and lists the
    /// chosen level's opponents (`UI_SPLevelMenu_SetMenuItems`, `ui_splevel.c`).
    ///
    /// The training and final tiers show their one level in the middle. The first map's bounds are worked out
    /// again each time, while the others keep those of the menu's opening.
    ///
    /// ```swift
    /// levelTiers.selectedSet += 1
    /// try setLevelMenuItems()
    /// ```
    ///
    /// - Throws: `EngineError` when `ui_spSelection` can't be set.
    mutating func setLevelMenuItems() throws(EngineError) {
        var tiers = levelTiers
        if tiers.selectedSet > tiers.currentSet {
            tiers.selectedArena = -1
        } else if tiers.selectedArena == -1 {
            tiers.selectedArena = 0
        }
        let isSpecial = tiers.selectedSet == tiers.trainingTier || tiers.selectedSet == tiers.finalTier
        if isSpecial { tiers.selectedArena = 0 }
        levelTiers = tiers
        let perTier = GameInformation.arenasPerTier
        if tiers.selectedArena != -1 {
            try services.setVariableValue(
                "ui_spSelection", to: Float(tiers.selectedSet * perTier + tiers.selectedArena))
        }
        let first = Self.levelMapsIndex
        if isSpecial {
            let arena = specialArenaInformation(tiers.selectedSet == tiers.trainingTier ? "training" : "final")
            setLevelMenuArena(0, level: (arena?.value(forKey: "num") ?? "").bytecodeInteger, arena: arena)
            levelMenu.selectedArena = arena
            placeFirstMap(x: 256, extraHeight: 32)
            levelMenu.mapCount = 1
            for slot in 1..<4 {
                menus[.singlePlayerLevel]?.items[first + slot].flags.insert(.inactive)
                levelMenu.pictureNames[slot] = ""
                menus[.singlePlayerLevel]?.items[first + slot].name = ""
                menus[.singlePlayerLevel]?.items[first + slot].bitmap.shader = 0
            }
        } else {
            placeFirstMap(x: 46, extraHeight: 18)
            levelMenu.mapCount = 4
            for slot in 0..<4 {
                let level = tiers.selectedSet * perTier + Int32(slot)
                setLevelMenuArena(slot, level: level, arena: arenaInformation(number: level))
            }
            if tiers.selectedArena != -1 {
                levelMenu.selectedArena = arenaInformation(number: tiers.selectedSet * perTier + tiers.selectedArena)
            }
        }
        let arrows: MenuItemFlags = [.inactive, .hidden]
        if tiers.selectedSet == tiers.minimumTier {
            menus[.singlePlayerLevel]?.items[first - 1].flags.formUnion(arrows)
        } else {
            menus[.singlePlayerLevel]?.items[first - 1].flags.subtract(arrows)
        }
        if tiers.selectedSet == tiers.maximumTier {
            menus[.singlePlayerLevel]?.items[first + 4].flags.formUnion(arrows)
        } else {
            menus[.singlePlayerLevel]?.items[first + 4].flags.subtract(arrows)
        }
        setLevelBots()
    }

    /// Moves the first map across and works out its bounds again, taller by the band under it, as id's
    /// `Bitmap_Init` and the following line do.
    ///
    /// - Parameters:
    ///   - x: Its new left.
    ///   - extraHeight: How much taller its bounds are than its picture.
    private mutating func placeFirstMap(x: Int32, extraHeight: Int32) {
        guard var map = item(.singlePlayerLevel, Self.levelMapsIndex) else { return }
        map.x = x
        initialiseItem(&map)
        map.bottom += extraHeight
        store(map, in: .singlePlayerLevel, at: Self.levelMapsIndex)
    }

    /// Shows a level in one of the four places: its map's name and picture, its best finish, and grayed when
    /// its tier is locked (`UI_SPLevelMenu_SetMenuArena`, `ui_splevel.c`).
    ///
    /// The picture is the level shot when it loads, otherwise the unknown map.
    ///
    /// - Parameters:
    ///   - slot: The place, 0 to 3.
    ///   - level: The level's number.
    ///   - arena: The level's info, or `nil`, read as empty.
    private mutating func setLevelMenuArena(_ slot: Int, level: Int32, arena: InfoString?) {
        let map = String(gameBytes: Array((arena?.value(forKey: "map") ?? "").gameBytes.prefix(63)))
        levelMenu.levelNames[slot] = String(gameBytes: map.gameBytes.prefix(15).map(\.uppercasedASCII))
        if let best = bestScore(level: level) {
            levelMenu.scores[slot] = min(best.score, 8)
            levelMenu.scoreSkills[slot] = best.skill
        }
        var picture = "levelshots/\(map).tga"
        if services.registerShaderWithoutMipmaps(picture) == 0 { picture = "menu/art/unknownmap" }
        levelMenu.pictureNames[slot] = picture
        guard var item = item(.singlePlayerLevel, Self.levelMapsIndex + slot) else { return }
        item.name = picture
        item.bitmap.shader = 0
        if levelTiers.selectedSet > levelTiers.currentSet {
            item.flags.insert(.grayed)
        } else {
            item.flags.remove(.grayed)
        }
        item.flags.remove(.inactive)
        store(item, in: .singlePlayerLevel, at: Self.levelMapsIndex + slot)
    }

    /// Lists the chosen level's opponents, at most seven, from its `bots` key, unless its tier is locked
    /// (`UI_SPLevelMenu_SetBots`, `ui_splevel.c`).
    ///
    /// A bot the bot files know gets its icon and its name; another keeps the name as written and no icon.
    /// Names lose their colours and are cut to 9 bytes.
    mutating func setLevelBots() {
        levelMenu.bots = []
        guard levelTiers.selectedSet <= levelTiers.currentSet else { return }
        var bots = Array((levelMenu.selectedArena?.value(forKey: "bots") ?? "").gameBytes.prefix(1023))
        bots.append(0)
        var index = 0
        while bots[index] != 0, levelMenu.bots.count < 7 {
            while bots[index] == UInt8(ascii: " ") { index += 1 }
            let start = index
            while bots[index] != 0, bots[index] != UInt8(ascii: " ") { index += 1 }
            let bot = String(gameBytes: Array(bots[start..<index]))
            if bots[index] != 0 { index += 1 }
            var picture: Int32 = 0
            var name = bot
            if let information = botInformation(name: bot) {
                let icon = playerIcon(information.value(forKey: "model") ?? "")
                picture = services.registerShaderWithoutMipmaps(icon)
                name = information.value(forKey: "name") ?? ""
            }
            name = String(gameBytes: Array(name.gameBytes.prefix(9))).withoutColourCodes
            levelMenu.bots.append((picture, name))
        }
    }

    /// Returns a model's icon: `icon_` and its skin, or the default skin's icon when that skin has none
    /// (`ServerPlayerIcon`, `ui_startserver.c`, and `PlayerIcon`, `ui_splevel.c`).
    ///
    /// Finding the icon registers its picture, as id's functions do.
    ///
    /// ```swift
    /// levelMenu.playerPicture = playerIcon(levelMenu.playerModel)
    /// ```
    ///
    /// - Parameter modelAndSkin: A bot's `model` key or the `model` variable: a model, and maybe a slash and a
    ///   skin.
    /// - Returns: The icon's path, cut to 63 bytes.
    func playerIcon(_ modelAndSkin: String) -> String {
        var model = Array(modelAndSkin.gameBytes.prefix(63))
        var skin = "default"
        if let slash = model.lastIndex(of: UInt8(ascii: "/")) {
            skin = String(gameBytes: Array(model[(slash + 1)...]))
            model.removeSubrange(slash...)
        }
        let name = String(gameBytes: model)
        let icon = formatted(capacity: 64, "models/players/%s/icon_%s.tga", .string(name), .string(skin))
        if services.registerShaderWithoutMipmaps(icon) == 0, !skin.matchesIgnoringCase("default") {
            return formatted(capacity: 64, "models/players/%s/icon_default.tga", .string(name))
        }
        return icon
    }

}
