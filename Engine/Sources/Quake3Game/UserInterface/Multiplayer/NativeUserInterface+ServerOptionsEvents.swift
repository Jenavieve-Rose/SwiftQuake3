// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Updates the slots when a type or the dedicated choice changes, starts the server, or closes the menu
    /// (`ServerOptions_Event`, `ui_startserver.c`).
    ///
    /// The dedicated spin control updates the slots on any event, getting or losing the cursor included.
    ///
    /// - Parameters:
    ///   - identifier: The control's `id`.
    ///   - event: What happened to it.
    /// - Throws: `EngineError` when starting the server or closing the menu fails.
    mutating func serverOptionsEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        switch ServerOptionsMenuItem(rawValue: identifier) {
        case .playerType where event == .activated: setPlayerSlots()
        case .maximumClients, .dedicated: setPlayerSlots()
        case .go where event == .activated: try startServerFromOptions()
        case .back where event == .activated: try popMenu()
        default: break
        }
    }

    /// Opens the bot select menu for the slot whose name was clicked (`ServerOptions_PlayerNameEvent`,
    /// `ui_startserver.c`).
    ///
    /// - Parameters:
    ///   - identifier: The slot.
    ///   - event: What happened to the name; only choosing it does anything.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func serverOptionsPlayerNameEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, (0..<Int32(Self.playerSlots)).contains(identifier) else { return }
        serverOptions.newBotIndex = identifier
        try botSelectMenu(serverOptions.playerNames[Int(identifier)])
    }

    /// Draws the hint below the limits (`ServerOptions_StatusBar`, `ui_startserver.c`).
    func drawServerOptionsStatusBar() {
        drawString(x: 320, y: 440, text: "0 = NO LIMIT", style: [.centre, .smallFont], colour: Self.colourWhite)
    }

    /// Puts a bot chosen in the bot select menu in its slot, then draws the level shot with the map and the
    /// game type in a black band below (`ServerOptions_LevelshotDraw`, `ui_startserver.c`).
    ///
    /// - Parameter index: The level shot's place among the menu's items.
    mutating func drawServerOptionsLevelshot(at index: Int) {
        if serverOptions.isNewBot {
            setPlayerName(Int(serverOptions.newBotIndex), to: serverOptions.newBotName)
            serverOptions.isNewBot = false
        }
        drawBitmap(menu: .serverOptions, index: index, hasFocus: menus[.serverOptions]?.cursor == index)
        guard let picture = item(.serverOptions, index) else { return }
        let bottom = picture.y + picture.bitmap.height
        fillRectangle(
            x: Float(picture.x), y: Float(bottom), width: Float(picture.bitmap.width), height: 40,
            colour: Self.colourBlack)
        let x = picture.x + picture.bitmap.width / 2
        drawString(
            x: x, y: bottom + 4, text: serverOptions.mapName, style: [.centre, .smallFont], colour: Self.colourOrange)
        let names = Self.serverOptionsGameTypeNames
        let type = Int(serverOptions.gameType)
        drawString(
            x: x, y: bottom + 4 + Self.smallHeight, text: names.indices.contains(type) ? names[type] : "",
            style: [.centre, .smallFont], colour: Self.colourOrange)
    }

    /// Draws a slot's name, highlighted with a bar and a blinking arrow while it has the cursor
    /// (`PlayerName_Draw`, `ui_startserver.c`).
    ///
    /// - Parameters:
    ///   - item: The name's item.
    ///   - hasFocus: Whether it has the cursor.
    func drawServerOptionsPlayerName(_ item: MenuItem, hasFocus: Bool) {
        var style: TextStyle = .smallFont
        let colour: SIMD4<Float>
        if item.flags.contains(.grayed) {
            colour = Self.textDisabled
        } else if hasFocus {
            colour = Self.textHighlight
            style.insert(.pulse)
        } else if item.flags.contains(.blink) {
            colour = Self.textHighlight
            style.insert(.blink)
        } else {
            colour = Self.textNormal
        }
        if hasFocus {
            fillRectangle(
                x: Float(item.left), y: Float(item.top), width: Float(item.right - item.left + 1),
                height: Float(item.bottom - item.top + 1), colour: Self.listBar)
            drawCharacter(
                x: item.x, y: item.y, character: Self.cursorCharacter, style: [.centre, .blink, .smallFont],
                colour: colour)
        }
        if let name = item.name {
            drawString(x: item.x - Self.smallWidth, y: item.y, text: name, style: style.union(.right), colour: colour)
        }
        drawString(
            x: item.x + Self.smallWidth, y: item.y, text: item.text.string ?? "", style: style, colour: colour)
    }
}
