// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The answer NO of the reset question (`ID_NO`, `ui_spreset.c`).
    static let resetNo: Int32 = 100

    /// The answer YES of the reset question (`ID_YES`, `ui_spreset.c`).
    static let resetYes: Int32 = 101

    /// Asks whether to clear the single-player progress, over the game when connected, with the cursor on NO
    /// (`UI_ResetMenu`, `ui_spreset.c`).
    ///
    /// Nothing in 1.32 opens this menu: the level menu's Reset asks through the confirmation menu instead. It is
    /// ported with the rest of `ui_spreset.c`.
    ///
    /// ```swift
    /// try resetMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func resetMenu() throws(EngineError) {
        registerPictures([MenuArt.cutFrame])
        let gap = NativeClientGame.proportionalGap
        let yesX = 320 - NativeClientGame.proportionalWidth("YES/NO") / 2
        resetSlashX = yesX + NativeClientGame.proportionalWidth("YES") + gap
        let noX = resetSlashX + NativeClientGame.proportionalWidth("/") + gap
        menus[.reset] = MenuFramework(
            draw: .reset, key: .reset, wrapsAround: true,
            isFullscreen: services.clientState().connectionState < Self.connectedState)
        for (title, identifier, x) in [("YES", Self.resetYes, yesX), ("NO", Self.resetNo, noX)] {
            var item = MenuItem(type: .proportionalText, x: x, y: 264)
            item.flags = [.leftJustify, .pulseIfFocus]
            item.callback = .reset
            item.identifier = identifier
            item.text = MenuText(string: title, style: [], colour: Self.colourRed)
            try addItem(item, to: .reset)
        }
        try pushMenu(.reset)
        try setCursor(of: .reset, to: 1)
    }

    /// Closes the question and, on YES, clears the progress and opens the level menu again on the first
    /// level (`Reset_MenuEvent`, `ui_spreset.c`).
    ///
    /// - Parameters:
    ///   - identifier: The answer's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a menu or a variable fails.
    mutating func resetMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        try popMenu()
        guard identifier != Self.resetNo else { return }
        try newGame()
        try services.setVariableValue("ui_spSelection", to: 0)
        try popMenu()
        try singlePlayerLevelMenu()
    }

    /// Answers on Y or N and moves between the answers on the arrows, then handles the key as any menu does
    /// (`Reset_MenuKey`, `ui_spreset.c`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when the answer's work fails.
    mutating func resetMenuKey(_ key: Int32) throws(EngineError) -> Int32 {
        var key = key
        switch key {
        case KeyNumber.keypadLeftArrow, KeyNumber.leftArrow, KeyNumber.keypadRightArrow, KeyNumber.rightArrow:
            key = KeyNumber.tab
        case Int32(UInt8(ascii: "n")), Int32(UInt8(ascii: "N")):
            try resetMenuEvent(Self.resetNo, event: .activated)
        case Int32(UInt8(ascii: "y")), Int32(UInt8(ascii: "Y")):
            try resetMenuEvent(Self.resetYes, event: .activated)
        default: break
        }
        return try defaultKey(.reset, key: key)
    }

    /// Draws the frame, the question and the slash, the answers, then the warning (`Reset_MenuDraw`,
    /// `ui_spreset.c`).
    ///
    /// - Throws: `EngineError` when an item's drawing fails.
    mutating func drawResetMenu() throws(EngineError) {
        drawNamedPicture(x: 142, y: 118, width: 359, height: 256, name: MenuArt.cutFrame)
        drawProportionalString(
            x: 320, y: 194 + 10, text: "RESET GAME?", style: [.centre, .inverse], colour: Self.colourRed)
        drawProportionalString(x: resetSlashX, y: 265, text: "/", style: .inverse, colour: Self.colourRed)
        try drawItems(of: .reset)
        drawResetGameWarning()
    }

    /// Draws the warning under the reset question (`UI_SPLevelMenu_ResetDraw`, `ui_splevel.c`, and the end of
    /// `Reset_MenuDraw`, `ui_spreset.c`).
    func drawResetGameWarning() {
        let lines = [
            "WARNING: This resets all of the", "single player game variables.", "Do this only if you want to",
            "start over from the beginning.",
        ]
        for (index, line) in lines.enumerated() {
            drawProportionalString(
                x: 320, y: 356 + NativeClientGame.proportionalHeight * Int32(index), text: line,
                style: [.centre, .smallFont], colour: Self.colourYellow)
        }
    }

    /// Clears the progress and opens the level menu again on the training tier, for the level menu's
    /// reset question (`UI_SPLevelMenu_ResetAction`, `ui_splevel.c`).
    ///
    /// The question is closed already; this closes the level menu before opening it again.
    ///
    /// - Throws: `EngineError` when a variable or a menu fails.
    mutating func resetSinglePlayerGame() throws(EngineError) {
        try newGame()
        try services.setVariableValue("ui_spSelection", to: -4)
        try popMenu()
        try singlePlayerLevelMenu()
    }
}
