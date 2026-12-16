// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Shows the credits, which any key but a character leaves by quitting (`UI_CreditMenu`, `ui_credits.c`).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func creditsMenu() throws(EngineError) {
        menus[.credits] = MenuFramework(draw: .credits, key: .credits, isFullscreen: true)
        try pushMenu(.credits)
    }

    /// Quits on a key, not a character (`UI_CreditMenu_Key`, `ui_credits.c`).
    ///
    /// - Parameter key: The key's number, with `K_CHAR_FLAG` for a character.
    /// - Returns: No sound.
    /// - Throws: `EngineError` when the command can't be queued.
    mutating func creditsKey(_ key: Int32) throws(EngineError) -> Int32 {
        if key & KeyNumber.characterFlag != 0 { return 0 }
        try services.executeText("quit\n", timing: .append)
        return 0
    }

    /// The credits, each a heading or a line of names (`UI_CreditMenu_Draw`, `ui_credits.c`).
    static let credits: [(isHeading: Bool, text: String)] = [
        (true, "Programming"), (false, "John Carmack, Robert A. Duffy, Jim Dose'"),
        (true, "Art"), (false, "Adrian Carmack, Kevin Cloud,"), (false, "Kenneth Scott, Seneca Menard, Fred Nilsson"),
        (true, "Game Designer"), (false, "Graeme Devine"),
        (true, "Level Design"), (false, "Tim Willits, Christian Antkow, Paul Jaquays"),
        (true, "CEO"), (false, "Todd Hollenshead"),
        (true, "Director of Business Development"), (false, "Marty Stratton"),
        (true, "Biz Assist and id Mom"), (false, "Donna Jackson"),
        (true, "Development Assistance"), (false, "Eric Webb"),
    ]

    /// Draws the credits and the copyright (`UI_CreditMenu_Draw`, `ui_credits.c`).
    ///
    /// A heading is 1.42 small lines below the line before it and a line of names one small line; the steps are
    /// added to a whole number, so each loses its fraction.
    func drawCredits() {
        let style: TextStyle = [.centre, .smallFont]
        var y: Int32 = 12
        drawProportionalString(x: 320, y: y, text: "id Software is:", style: style, colour: Self.colourWhite)
        for line in Self.credits {
            // 1.42 * PROP_HEIGHT * PROP_SMALL_SIZE_SCALE is 28.755, PROP_HEIGHT * PROP_SMALL_SIZE_SCALE 20.25.
            y += line.isHeading ? 28 : 20
            drawProportionalString(x: 320, y: y, text: line.text, style: style, colour: Self.colourWhite)
        }
        // 1.35 * PROP_HEIGHT * PROP_SMALL_SIZE_SCALE is 27.3375.
        y += 27
        drawString(
            x: 320, y: y, text: "To order: 1-800-idgames     www.quake3arena.com     www.idsoftware.com",
            style: style, colour: Self.colourRed)
        y += Self.smallHeight
        drawString(
            x: 320, y: y, text: "Quake III Arena(c) 1999-2000, Id Software, Inc.  All Rights Reserved",
            style: style, colour: Self.colourRed)
    }
}
