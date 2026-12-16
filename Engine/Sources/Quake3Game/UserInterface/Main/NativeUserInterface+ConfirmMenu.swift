// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The answer NO (`ID_CONFIRM_NO`, `ui_confirm.c`).
    static let confirmNo: Int32 = 10

    /// The answer YES, or a message's OK (`ID_CONFIRM_YES`).
    static let confirmYes: Int32 = 11

    /// The connection state from which a question is drawn over the game rather than full screen
    /// (`CA_CONNECTED`).
    static let connectedState: Int32 = 5

    /// Asks a question in red, centred and inverse, with the cursor on NO (`UI_ConfirmMenu`, `ui_confirm.c`).
    ///
    /// ```swift
    /// try confirmMenu("EXIT GAME?", drawing: nil, action: .exitGame)
    /// ```
    ///
    /// - Parameters:
    ///   - question: The question.
    ///   - drawing: What is drawn below it, or `nil`.
    ///   - action: What the answer does, or `nil`.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func confirmMenu(_ question: String, drawing: ConfirmDrawing?, action: ConfirmAction?)
        throws(EngineError)
    {
        try confirmMenu(question, style: [.centre, .inverse], drawing: drawing, action: action)
    }

    /// Asks a question drawn in a given style (`UI_ConfirmMenu_Style`, `ui_confirm.c`).
    ///
    /// YES and NO sit centred as one `YES/NO` under the question.
    ///
    /// - Parameters:
    ///   - question: The question.
    ///   - style: How the question is drawn.
    ///   - drawing: What is drawn below it, or `nil`.
    ///   - action: What the answer does, or `nil`.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func confirmMenu(
        _ question: String, style: TextStyle, drawing: ConfirmDrawing?, action: ConfirmAction?
    ) throws(EngineError) {
        cacheConfirmMenu()
        let gap = NativeClientGame.proportionalGap
        let whole = NativeClientGame.proportionalWidth("YES/NO")
        let yesWidth = NativeClientGame.proportionalWidth("YES") + gap
        let slashWidth = NativeClientGame.proportionalWidth("/") + gap
        let yesX = 320 - whole / 2
        let slashX = yesX + yesWidth
        confirm = ConfirmState(question: question, style: style, slashX: slashX, action: action, drawing: drawing)
        menus[.confirm] = MenuFramework(
            draw: .confirm, key: .confirm, wrapsAround: true,
            isFullscreen: services.clientState().connectionState < Self.connectedState)
        try addItem(answer("YES", identifier: Self.confirmYes, x: yesX, y: 264), to: .confirm)
        try addItem(answer("NO", identifier: Self.confirmNo, x: slashX + slashWidth, y: 264), to: .confirm)
        try pushMenu(.confirm)
        try setCursor(of: .confirm, to: 1)
    }

    /// Shows a message's lines with an OK (`UI_Message`, `ui_confirm.c`).
    ///
    /// - Parameter lines: The lines, drawn small, centred and inverse.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func message(_ lines: [String]) throws(EngineError) {
        cacheConfirmMenu()
        confirm = ConfirmState(style: [.centre, .inverse, .smallFont], lines: lines)
        menus[.confirm] = MenuFramework(
            draw: .message, key: .confirm, wrapsAround: true,
            isFullscreen: services.clientState().connectionState < Self.connectedState)
        let x = 320 - NativeClientGame.proportionalWidth("OK") / 2
        try addItem(answer("OK", identifier: Self.confirmYes, x: x, y: 280), to: .confirm)
        try pushMenu(.confirm)
        try setCursor(of: .confirm, to: 0)
    }

    /// Returns one of a question's answers: red text, drawn from its left, that pulses with the cursor.
    ///
    /// - Parameters:
    ///   - title: The answer.
    ///   - identifier: Its `id`.
    ///   - x: Its left, in the layout.
    ///   - y: Its top.
    /// - Returns: The item.
    private func answer(_ title: String, identifier: Int32, x: Int32, y: Int32) -> MenuItem {
        var item = MenuItem(type: .proportionalText, x: x, y: y)
        item.flags = [.leftJustify, .pulseIfFocus]
        item.callback = .confirm
        item.identifier = identifier
        item.text = MenuText(string: title, style: [], colour: Self.colourRed)
        return item
    }

    /// Closes the question and does what the answer says (`ConfirmMenu_Event`, `ui_confirm.c`).
    ///
    /// Any answer but NO counts as yes, as a message's OK does.
    ///
    /// - Parameters:
    ///   - identifier: The answer's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when closing the menu or the action fails.
    mutating func confirmMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        try popMenu()
        let result = identifier != Self.confirmNo
        switch confirm.action {
        case nil: break
        case .quitIfRefused:
            if !result { try services.executeText("quit\n", timing: .append) }
        case .exitGame:
            guard result else { return }
            try popMenu()
            try creditsMenu()
        case .resetDefaults:
            guard result else { return }
            try services.executeText("exec default.cfg\n", timing: .append)
            try services.executeText("cvar_restart\n", timing: .append)
            try services.executeText("vid_restart\n", timing: .append)
        case .restartArena:
            guard result else { return }
            try popMenu()
            try services.executeText("map_restart 0\n", timing: .append)
        case .enablePunkBuster: try confirmPunkBuster(isEnabling: true, result: result)
        case .disablePunkBuster: try confirmPunkBuster(isEnabling: false, result: result)
        case .resetGame: if result { try resetSinglePlayerGame() }
        }
    }

    /// Answers on Y or N and moves between the answers on the arrows, then handles the key as any menu does
    /// (`ConfirmMenu_Key`, `ui_confirm.c`).
    ///
    /// After an answer the key still goes to the question's items, as in id.
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when the answer's work fails.
    mutating func confirmMenuKey(_ key: Int32) throws(EngineError) -> Int32 {
        var key = key
        switch key {
        case KeyNumber.keypadLeftArrow, KeyNumber.leftArrow, KeyNumber.keypadRightArrow, KeyNumber.rightArrow:
            key = KeyNumber.tab
        case Int32(UInt8(ascii: "n")), Int32(UInt8(ascii: "N")):
            try confirmMenuEvent(Self.confirmNo, event: .activated)
        case Int32(UInt8(ascii: "y")), Int32(UInt8(ascii: "Y")):
            try confirmMenuEvent(Self.confirmYes, event: .activated)
        default: break
        }
        return try defaultKey(.confirm, key: key)
    }

    /// Draws the frame, the question and the slash, then the answers and what goes below
    /// (`ConfirmMenu_Draw`, `ui_confirm.c`).
    ///
    /// - Throws: `EngineError` when an item's drawing fails.
    mutating func drawConfirmMenu() throws(EngineError) {
        drawNamedPicture(x: 142, y: 118, width: 359, height: 256, name: MenuArt.cutFrame)
        drawProportionalString(x: 320, y: 204, text: confirm.question, style: confirm.style, colour: Self.colourRed)
        drawProportionalString(x: confirm.slashX, y: 265, text: "/", style: .inverse, colour: Self.colourRed)
        try drawItems(of: .confirm)
        drawConfirmExtra()
    }

    /// Draws the frame and a message's lines, then the OK (`MessageMenu_Draw`, `ui_confirm.c`).
    ///
    /// - Throws: `EngineError` when an item's drawing fails.
    mutating func drawMessageMenu() throws(EngineError) {
        drawNamedPicture(x: 142, y: 118, width: 359, height: 256, name: MenuArt.cutFrame)
        for (index, line) in confirm.lines.enumerated() {
            drawProportionalString(
                x: 320, y: 188 + Int32(index) * 18, text: line, style: confirm.style, colour: Self.colourRed)
        }
        try drawItems(of: .confirm)
        drawConfirmExtra()
    }

    /// Draws what the question shows below itself, if anything (the `draw` given to `UI_ConfirmMenu`).
    private func drawConfirmExtra() {
        switch confirm.drawing {
        case nil: break
        case .resetGameWarning: drawResetGameWarning()
        case .resetDefaultsWarning:
            // Setup_ResetDefaults_Draw, ui_setup.c.
            let height = NativeClientGame.proportionalHeight
            drawProportionalString(
                x: 320, y: 356, text: "WARNING: This will reset *ALL*", style: [.centre, .smallFont],
                colour: Self.colourYellow)
            drawProportionalString(
                x: 320, y: 356 + height, text: "options to their default values.", style: [.centre, .smallFont],
                colour: Self.colourYellow)
        }
    }
}
