// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Draws the level menu: the player's name, the items, the medals' counts, the tier, and unless the tier is
    /// locked the levels' names, marks and frames, the chosen level's name and its opponents
    /// (`UI_SPLevelMenu_MenuDraw`, `ui_splevel.c`).
    ///
    /// When `iamacheater` has unlocked the levels the menu is opened again in place of drawing. A change of the
    /// `model` variable changes the player's picture.
    ///
    /// - Throws: `EngineError` when reopening the menu or an item's drawing fails.
    mutating func drawSinglePlayerLevelMenu() throws(EngineError) {
        if isLevelMenuReinitialised {
            try popMenu()
            try singlePlayerLevelMenu()
            return
        }
        let name = String(gameBytes: Array(services.variableText("name").gameBytes.prefix(31))).withoutColourCodes
        drawProportionalString(x: 320, y: 314, text: name, style: [.centre, .smallFont], colour: Self.colourOrange)
        let model = String(gameBytes: Array(services.variableText("model").gameBytes.prefix(1023)))
        if !model.matchesIgnoringCase(levelMenu.playerModel) {
            levelMenu.playerModel = String(gameBytes: Array(model.gameBytes.prefix(63)))
            levelMenu.playerPicture = playerIcon(levelMenu.playerModel)
            menus[.singlePlayerLevel]?.items[Self.levelPlayerIndex].name = levelMenu.playerPicture
            menus[.singlePlayerLevel]?.items[Self.levelPlayerIndex].bitmap.shader = 0
        }
        try drawItems(of: .singlePlayerLevel)
        drawLevelAwards()
        drawProportionalString(
            x: 18, y: 38, text: "Tier \(levelTiers.selectedSet + 1)", style: .smallFont, colour: Self.colourOrange)
        let maps = (0..<levelMenu.mapCount).compactMap { item(.singlePlayerLevel, Self.levelMapsIndex + $0) }
        for map in maps {
            fillRectangle(x: Float(map.x), y: Float(map.y + 96), width: 128, height: 18, colour: Self.colourBlack)
        }
        if levelTiers.selectedSet > levelTiers.currentSet {
            drawProportionalString(
                x: 320, y: 216, text: "ACCESS DENIED", style: [.centre, .bigFont], colour: Self.colourRed)
            return
        }
        drawLevels(maps)
        var map = Array((levelMenu.selectedArena?.value(forKey: "map") ?? "").gameBytes.prefix(19))
        map = map.map(\.uppercasedASCII)
        let longName = levelMenu.selectedArena?.value(forKey: "longname") ?? ""
        let title = formatted(capacity: 64, "%s: %s", .string(String(gameBytes: map)), .string(longName))
        drawProportionalString(x: 320, y: 192, text: title, style: [.centre, .smallFont], colour: Self.colourOrange)
        let bots = levelMenu.bots
        let pad = Int32(7 - bots.count) * (64 + 26) / 2
        for (index, bot) in bots.enumerated() {
            let x = 18 + pad + (64 + 26) * Int32(index)
            if bot.picture != 0 {
                drawHandlePicture(x: Float(x), y: 216, width: 64, height: 64, shader: bot.picture)
            } else {
                fillRectangle(x: Float(x), y: 216, width: 64, height: 64, colour: Self.colourBlack)
                drawProportionalString(x: x + 22, y: 216 + 18, text: "?", style: .bigFont, colour: Self.colourOrange)
            }
            drawString(x: x, y: 216 + 64, text: bot.name, style: .smallFont, colour: Self.colourOrange)
        }
    }

    /// Draws the count under each medal shown, in thousands or millions when large; a count of 1 shows none.
    private func drawLevelAwards() {
        var shown: Int32 = 0
        for level in levelMenu.awardLevels where level > 0 {
            let x = shown & 1 != 0 ? 224 - (shown - 1) / 2 * (48 + 16) : 368 + shown / 2 * (48 + 16)
            shown += 1
            if level == 1 { continue }
            let text: String
            if level >= 1_000_000 {
                text = "\(level / 1_000_000)m"
            } else if level >= 1000 {
                text = "\(level / 1000)k"
            } else {
                text = "\(level)"
            }
            drawString(x: x + 24, y: Self.levelAwardsY + 48, text: text, style: .centre, colour: Self.colourYellow)
        }
    }

    /// Draws each level's name, its mark when it was won, and the pulsing frame round the chosen level or the
    /// one with the cursor.
    ///
    /// - Parameter maps: The tier's map items, in order.
    private func drawLevels(_ maps: [MenuItem]) {
        var colour = Self.colourWhite
        colour.w = 0.5 + 0.5 * GameMath.sine(Float(realTime / Self.pulseDivisor))
        let cursor = itemAtCursor(of: .singlePlayerLevel)
        for (slot, map) in maps.enumerated() {
            let (x, y) = (map.x, map.y)
            drawString(
                x: x + 64, y: y + 96, text: levelMenu.levelNames[slot], style: [.centre, .smallFont],
                colour: Self.colourOrange)
            if levelMenu.scores[slot] == 1 {
                let mark = levelMenu.completePictures[Int(levelMenu.scoreSkills[slot]) - 1]
                drawHandlePicture(x: Float(x), y: Float(y), width: 128, height: 96, shader: mark)
            }
            let hasCursor = cursor == Self.levelMapsIndex + slot
            if slot == Int(levelTiers.selectedArena) {
                if hasCursor { services.setColour(colour) }
                drawHandlePicture(
                    x: Float(x - 1), y: Float(y - 1), width: 130, height: 130 - 14, shader: levelMenu.selectedPicture)
                services.setColour(nil)
            } else if hasCursor {
                services.setColour(colour)
                drawHandlePicture(
                    x: Float(x - 31), y: Float(y - 30), width: 256, height: 256 - 27, shader: levelMenu.focusPicture)
                services.setColour(nil)
            }
        }
    }
}
