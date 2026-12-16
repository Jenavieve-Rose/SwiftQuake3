// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The CD-key menu's items, as their `id`s in `ui_cdkey.c`.
enum CDKeyMenuItem: Int32 {
    /// The key's field (`ID_CDKEY`).
    case key = 10

    /// Accept, which stores a key that isn't empty (`ID_ACCEPT`).
    case accept = 11

    /// Back (`ID_BACK`).
    case back = 12
}

extension NativeUserInterface {
    /// The letters and digits a CD key is made of (`UI_CDKeyMenu_PreValidateKey`, `ui_cdkey.c`).
    static let cdKeyCharacters = Set("237abcdghjlprstw".gameBytes)

    /// The key's field among the menu's items, after the banner and the frame.
    static let cdKeyFieldIndex = 2

    /// Opens the CD key's entry for the `ui_cdkey` command (`UI_CDKeyMenu_f`, `ui_cdkey.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func cdKeyMenuCommand() throws(EngineError) {
        try cdKeyMenu()
    }

    /// Opens the CD key's entry, filled with the key unless it is wrong (`UI_CDKeyMenu` and
    /// `UI_CDKeyMenu_Init`, `ui_cdkey.c`).
    ///
    /// Opening it marks the key as checked. It has a Back button only over another menu.
    ///
    /// ```swift
    /// try cdKeyMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when a variable, the key or the menu fails.
    mutating func cdKeyMenu() throws(EngineError) {
        try services.setVariable("ui_cdkeychecked", to: "1")
        cacheCDKeyMenu()
        menus[.cdKey] = MenuFramework(wrapsAround: true, isFullscreen: true)
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.text = MenuText(string: "CD KEY", style: .centre, colour: Self.colourWhite)
        var frame = MenuItem(type: .bitmap, name: MenuArt.cutFrame, x: 142, y: 118)
        frame.flags = .inactive
        frame.bitmap.width = 359
        frame.bitmap.height = 256
        var field = MenuItem(type: .field, name: "CD Key:", x: 280, y: 232)
        field.flags = .lowerCase
        field.field.widthInCharacters = 16
        field.field.maximumCharacters = 16
        field.ownerDraw = .cdKey
        let accept = button(
            MenuArt.cdKey[0], focus: MenuArt.cdKey[1], identifier: CDKeyMenuItem.accept.rawValue, callback: .cdKey,
            onRight: true)
        let back = button(
            "menu/art/back_0", focus: "menu/art/back_1", identifier: CDKeyMenuItem.back.rawValue, callback: .cdKey,
            onRight: false)
        for item in [banner, frame, field, accept] { try addItem(item, to: .cdKey) }
        if !stack.isEmpty { try addItem(back, to: .cdKey) }
        let key = String(gameBytes: Array(try services.cdKey().gameBytes.prefix(16)))
        menus[.cdKey]?.items[Self.cdKeyFieldIndex].field.text = services.verifyCDKey(key, checksum: nil) ? key : ""
        try pushMenu(.cdKey)
    }

    /// Returns a 128 by 64 button at the bottom of the screen that pulses with the cursor (the Back, Accept,
    /// Load and Fight buttons of the `q3_ui` menus).
    ///
    /// - Parameters:
    ///   - picture: The picture.
    ///   - focus: The picture with the cursor on it.
    ///   - identifier: The item's `id`.
    ///   - callback: The menu's callback.
    ///   - onRight: `true` for the bottom right corner; `false` for the bottom left.
    /// - Returns: The item.
    func button(
        _ picture: String, focus: String, identifier: Int32, callback: MenuCallback, onRight: Bool
    ) -> MenuItem {
        var item = MenuItem(type: .bitmap, name: picture, x: onRight ? 640 : 0, y: 480 - 64)
        item.flags = [onRight ? .rightJustify : .leftJustify, .pulseIfFocus]
        item.identifier = identifier
        item.callback = callback
        item.bitmap.width = 128
        item.bitmap.height = 64
        item.bitmap.focusPicture = focus
        return item
    }

    /// Stores the key on Accept and closes the menu on Accept or Back (`UI_CDKeyMenu_Event`, `ui_cdkey.c`).
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the key can't be stored or the menu closed.
    mutating func cdKeyMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch CDKeyMenuItem(rawValue: identifier) {
        case .accept:
            let key = menus[.cdKey]?.items[Self.cdKeyFieldIndex].field.text ?? ""
            if !key.isEmpty { try services.setCDKey(key) }
            try popMenu()
        case .back: try popMenu()
        case .key, nil: break
        }
    }

    /// Returns 1 for a key that isn't 16 characters long, -1 for one with a character no key has, or 0
    /// (`UI_CDKeyMenu_PreValidateKey`, `ui_cdkey.c`).
    ///
    /// - Parameter key: The key typed.
    /// - Returns: What the key looks like.
    static func prevalidateCDKey(_ key: String) -> Int32 {
        let bytes = key.gameBytes
        guard bytes.count == 16 else { return 1 }
        return bytes.allSatisfy { cdKeyCharacters.contains($0) } ? 0 : -1
    }

    /// Draws the key on a bar with its cursor, and what the key looks like below (`UI_CDKeyMenu_DrawKey`,
    /// `ui_cdkey.c`).
    ///
    /// - Parameters:
    ///   - item: The key's field.
    ///   - hasFocus: Whether the field has the cursor.
    func drawCDKey(_ item: MenuItem, hasFocus: Bool) {
        let x: Int32 = 320 - 8 * Self.bigSize
        let y: Int32 = 240 - Self.bigSize / 2
        fillRectangle(
            x: Float(x), y: Float(y), width: Float(16 * Self.bigSize), height: Float(Self.bigSize),
            colour: Self.listBar)
        drawString(
            x: x, y: y, text: item.field.text, style: [], colour: hasFocus ? Self.colourYellow : Self.colourOrange)
        if hasFocus {
            let cursor: Int32 = services.isOverstriking ? 11 : 10
            drawCharacter(
                x: x + item.field.cursor * Self.bigSize, y: y, character: cursor, style: .blink,
                colour: Self.colourWhite)
        }
        switch Self.prevalidateCDKey(item.field.text) {
        case 1:
            drawProportionalString(
                x: 320, y: 376, text: "Please enter your CD Key", style: [.centre, .smallFont],
                colour: Self.colourYellow)
        case 0:
            drawProportionalString(
                x: 320, y: 376, text: "The CD Key appears to be valid, thank you", style: [.centre, .smallFont],
                colour: Self.colourWhite)
        default:
            drawProportionalString(
                x: 320, y: 376, text: "The CD Key is not valid", style: [.centre, .smallFont],
                colour: Self.colourRed)
        }
    }
}
