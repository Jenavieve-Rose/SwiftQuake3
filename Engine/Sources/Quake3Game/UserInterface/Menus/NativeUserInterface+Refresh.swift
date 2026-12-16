// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Drawing a frame of the menus (`UI_Refresh`, `ui_atoms.c`, and `Menu_Draw`, `ui_qmenu.c`).
extension NativeUserInterface {
    /// Draws the active menu over its background, then the cursor, then plays the sound of a menu opening if
    /// one opened (`UI_Refresh`).
    ///
    /// Nothing is drawn unless the module catches keys, but the time still moves on.
    ///
    /// - Parameter time: The client's real time, in milliseconds.
    /// - Throws: `EngineError` when a menu's drawing stops the level.
    mutating func draw(at time: Int32) throws(EngineError) {
        frameTime = time &- realTime
        realTime = time
        guard services.keyCatchers & Self.userInterfaceCatcher != 0 else { return }
        try updateVariables()
        if let menu = activeMenu {
            if let framework = menus[menu], framework.isFullscreen {
                let background = framework.showsLogo ? media.background : media.backgroundWithoutLogo
                drawHandlePicture(
                    x: 0, y: 0, width: Float(Self.screenWidth), height: Float(Self.screenHeight), shader: background)
            }
            if let draw = menus[menu]?.draw {
                try drawMenu(draw, menu)
            } else {
                try drawItems(of: menu)
            }
            if isFirstDraw {
                try moveCursor(x: 0, y: 0)
                isFirstDraw = false
            }
        }
        services.setColour(nil)
        drawHandlePicture(
            x: Float(cursorX - 16), y: Float(cursorY - 16), width: 32, height: 32, shader: media.cursor)
        if isDebugging {
            drawString(
                x: 0, y: 0, text: "(\(cursorX),\(cursorY))", style: .smallFont, colour: Self.colourRed)
        }
        if playsEnterSound {
            try services.startLocalSound(media.inSound, channel: Self.localSoundChannel)
            playsEnterSound = false
        }
    }

    /// Draws each item of a menu that is not hidden, with its bounds when debugging, then the status line of
    /// the item with the cursor (`Menu_Draw`).
    ///
    /// - Parameter menu: The menu.
    /// - Throws: `EngineError` when an owner's drawing stops the level.
    mutating func drawItems(of menu: MenuIdentifier) throws(EngineError) {
        let count = menus[menu]?.items.count ?? 0
        for index in 0..<count {
            guard let target = item(menu, index) else { continue }
            if target.flags.contains(.hidden) { continue }
            if let ownerDraw = target.ownerDraw {
                try drawOwnerItem(ownerDraw, menu: menu, item: index)
            } else {
                drawItem(menu: menu, index: index)
            }
            if isDebugging, let drawn = item(menu, index), !drawn.flags.contains(.inactive) {
                let colour = drawn.flags.contains(.hasMouseFocus) ? Self.colourYellow : Self.colourWhite
                drawRectangle(
                    x: Float(drawn.left), y: Float(drawn.top), width: Float(drawn.right - drawn.left + 1),
                    height: Float(drawn.bottom - drawn.top + 1), colour: colour)
            }
        }
        if let index = itemAtCursor(of: menu), let statusBar = item(menu, index)?.statusBar {
            try drawStatusBar(statusBar, menu: menu, item: index)
        }
    }

    /// Draws an item as its type draws it (the switch of `Menu_Draw`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    mutating func drawItem(menu: MenuIdentifier, index: Int) {
        guard let target = item(menu, index) else { return }
        let hasFocus = menus[menu]?.cursor == index
        switch target.type {
        case .radioButton: drawRadioButton(target, hasFocus: hasFocus)
        case .field: drawField(menu: menu, index: index, hasFocus: hasFocus)
        case .slider: drawSlider(menu: menu, index: index, hasFocus: hasFocus)
        case .spinControl: drawSpinControl(target, hasFocus: hasFocus)
        case .action: drawAction(target, hasFocus: hasFocus)
        case .bitmap: drawBitmap(menu: menu, index: index, hasFocus: hasFocus)
        case .text: drawText(target)
        case .scrollList: drawScrollList(target, hasFocus: hasFocus)
        case .proportionalText: drawProportionalText(target, hasFocus: hasFocus)
        case .bannerText: drawBannerText(target)
        }
    }
}
