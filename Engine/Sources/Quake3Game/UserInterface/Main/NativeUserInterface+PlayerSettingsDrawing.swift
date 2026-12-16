// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Returns the style and colour of a player setting's label: small, orange, or pulsing yellow with the
    /// cursor (the start of each `PlayerSettings_Draw*` function, `ui_playersettings.c`).
    ///
    /// - Parameter hasFocus: Whether the item has the cursor.
    /// - Returns: The style and colour.
    private static func settingLook(hasFocus: Bool) -> (style: TextStyle, colour: SIMD4<Float>) {
        hasFocus ? ([.smallFont, .pulse], textHighlight) : (.smallFont, textNormal)
    }

    /// Draws the label, the name with its colours unless it has the cursor, the field's cursor, and the name
    /// without colours large at the bottom (`PlayerSettings_DrawName`, `ui_playersettings.c`).
    ///
    /// - Parameters:
    ///   - item: The name's field.
    ///   - hasFocus: Whether the field has the cursor.
    func drawPlayerName(_ item: MenuItem, hasFocus: Bool) {
        let (style, labelColour) = Self.settingLook(hasFocus: hasFocus)
        drawProportionalString(x: item.x, y: item.y, text: "Name", style: style, colour: labelColour)
        let left = item.x + 64
        let y = item.y + NativeClientGame.proportionalHeight
        let bytes = item.field.bytes
        var colour = NativeClientGame.colourTable[7]
        var x = left
        var index = 0
        while index < bytes.count, bytes[index] != 0 {
            if !hasFocus, NativeClientGame.isColourCode(bytes, at: index) {
                let code = Int(bytes[index + 1] &- UInt8(ascii: "0")) & 7
                colour = NativeClientGame.colourTable[code == 0 ? 7 : code]
                index += 2
                continue
            }
            drawCharacter(x: x, y: y, character: Int32(Int8(bitPattern: bytes[index])), style: style, colour: colour)
            index += 1
            x += Self.smallWidth
        }
        if hasFocus {
            let cursor: Int32 = services.isOverstriking ? 11 : 10
            var cursorStyle = style
            cursorStyle.remove(.pulse)
            cursorStyle.insert(.blink)
            drawCharacter(
                x: left + item.field.cursor * Self.smallWidth, y: y, character: cursor, style: cursorStyle,
                colour: Self.colourWhite)
        }
        let name = String(gameBytes: Array(bytes.prefix(31))).withoutColourCodes
        drawProportionalString(x: 320, y: 440, text: name, style: [.centre, .bigFont], colour: Self.textNormal)
    }

    /// Draws the handicap's label and value (`PlayerSettings_DrawHandicap`, `ui_playersettings.c`).
    ///
    /// - Parameters:
    ///   - item: The handicap's spin control.
    ///   - hasFocus: Whether it has the cursor.
    func drawHandicap(_ item: MenuItem, hasFocus: Bool) {
        let (style, colour) = Self.settingLook(hasFocus: hasFocus)
        drawProportionalString(x: item.x, y: item.y, text: "Handicap", style: style, colour: colour)
        let value = Self.handicaps.indices.contains(Int(item.value)) ? Self.handicaps[Int(item.value)] : ""
        drawProportionalString(
            x: item.x + 64, y: item.y + NativeClientGame.proportionalHeight, text: value, style: style,
            colour: colour)
    }

    /// Draws the effects' label, the bar of colours and the marker on the one chosen
    /// (`PlayerSettings_DrawEffects`, `ui_playersettings.c`).
    ///
    /// - Parameters:
    ///   - item: The effects' spin control.
    ///   - hasFocus: Whether it has the cursor.
    func drawEffects(_ item: MenuItem, hasFocus: Bool) {
        let (style, colour) = Self.settingLook(hasFocus: hasFocus)
        drawProportionalString(x: item.x, y: item.y, text: "Effects", style: style, colour: colour)
        let height = NativeClientGame.proportionalHeight
        drawHandlePicture(
            x: Float(item.x + 64), y: Float(item.y + height + 8), width: 128, height: 8,
            shader: playerSettings.effectsBase)
        let marker =
            playerSettings.effects.indices.contains(Int(item.value)) ? playerSettings.effects[Int(item.value)] : 0
        drawHandlePicture(
            x: Float(item.x + 64 + item.value * 16 + 8), y: Float(item.y + height + 6), width: 16, height: 12,
            shader: marker)
    }

    /// Draws the player model, loading it again when the `model` variable has changed
    /// (`PlayerSettings_DrawPlayer`, `ui_playersettings.c`).
    ///
    /// - Parameter item: The model's item, which gives its box.
    /// - Throws: `EngineError` when the model's files or its drawing fail.
    mutating func drawPlayerSettingsModel(_ item: MenuItem) throws(EngineError) {
        let model = String(gameBytes: Array(services.variableText("model").gameBytes.prefix(63)))
        var player = playerSettings.player
        if model != playerSettings.modelName {
            try setPlayerModel(&player, to: model)
            playerSettings.modelName = model
            setPlayerInformation(
                &player, legsAnimation: Animation.legsIdle.rawValue, torsoAnimation: Animation.torsoStand.rawValue,
                viewAngles: Vector3(0, 180 - 30, 0), moveAngles: Vector3(0, 0, 0),
                weapon: Weapon.machineGun.rawValue, isChatting: false)
        }
        try drawPlayer(
            x: Float(item.x), y: Float(item.y), width: Float(item.bitmap.width), height: Float(item.bitmap.height),
            player: &player, time: realTime / 2)
        playerSettings.player = player
    }
}
