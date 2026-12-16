// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The colour of a binding without the cursor (`controls_binding_color`, `ui_controls2.c`).
    static let bindingColour = SIMD4<Float>(1, 0.43, 0, 1)

    /// Answers a tab, the back button or a switch or slider (`Controls_MenuEvent`, `ui_controls2.c`).
    ///
    /// id's defaults, save-and-exit and exit buttons are never added to the menu, so their cases aren't ported.
    ///
    /// - Parameters:
    ///   - identifier: The item's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set or the menu closed.
    mutating func controlsEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch identifier {
        case 100...103:
            // `ID_MOVEMENT` to `ID_MISC` choose `C_MOVEMENT` to `C_MISC`, in the same order.
            controls.section = Int(identifier - 100)
            updateControls()
        case 105:
            if controls.hasChanges { try saveControls() }
            try popMenu()
        case 34...41: controls.hasChanges = true
        default: break
        }
    }

    /// Poses the model for the binding at the cursor, or starts waiting for its new key (`Controls_ActionEvent`).
    ///
    /// - Parameters:
    ///   - identifier: The binding's `id`, its command's number.
    ///   - event: What happened to it.
    mutating func controlBindingEvent(_ identifier: Int32, event: MenuEvent) {
        switch event {
        case .lostFocus: updateControlsModel(.idle)
        case .gotFocus:
            guard ControlBinding.all.indices.contains(Int(identifier)) else { return }
            updateControlsModel(ControlBinding.all[Int(identifier)].animation)
        case .activated where !controls.isWaitingForKey:
            controls.isWaitingForKey = true
            updateControls()
        default: break
        }
    }

    /// Binds the key pressed while waiting, or clears the binding at the cursor on Backspace or Delete, taking
    /// the key from any other command; stores the changes on leaving (`Controls_MenuKey`).
    ///
    /// - Parameter key: The key.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when a variable can't be set or the default handling stops the level.
    mutating func controlsKey(_ key: Int32) throws(EngineError) -> Int32 {
        var key = key
        if !controls.isWaitingForKey {
            switch key {
            case KeyNumber.backspace, KeyNumber.delete, KeyNumber.keypadDelete: key = -1
            case KeyNumber.mouse2, KeyNumber.escape:
                if controls.hasChanges { try saveControls() }
                return try defaultKey(.controls, key: key)
            default: return try defaultKey(.controls, key: key)
            }
        } else {
            if key & KeyNumber.characterFlag != 0 { return try defaultKey(.controls, key: key) }
            if key == KeyNumber.escape {
                controls.isWaitingForKey = false
                updateControls()
                return media.outSound
            }
            if key == Int32(UInt8(ascii: "`")) { return try defaultKey(.controls, key: key) }
        }
        controls.hasChanges = true
        if key != -1 {
            for number in controls.keys.indices {
                if controls.keys[number].1 == key { controls.keys[number].1 = -1 }
                if controls.keys[number].0 == key { controls.keys[number] = (controls.keys[number].1, -1) }
            }
        }
        let cursor = menus[.controls]?.cursor ?? 0
        let identifier = item(.controls, cursor)?.identifier ?? -1
        let isFound = ControlBinding.all.indices.contains(Int(identifier))
        if isFound { assignKey(key, to: Int(identifier)) }
        controls.isWaitingForKey = false
        if isFound {
            updateControls()
            return media.outSound
        }
        return try defaultKey(.controls, key: key)
    }

    /// Gives a command a key, its second if it has one already, or clears its keys when the key is -1.
    ///
    /// - Parameters:
    ///   - key: The key, or -1 to clear.
    ///   - number: The command's number.
    private mutating func assignKey(_ key: Int32, to number: Int) {
        let (first, second) = controls.keys[number]
        if key == -1 {
            if first != -1 { services.setKeyBinding(first, to: "") }
            if second != -1 { services.setKeyBinding(second, to: "") }
            controls.keys[number] = (-1, -1)
        } else if first == -1 {
            controls.keys[number].0 = key
        } else if first != key && second == -1 {
            controls.keys[number].1 = key
        } else {
            services.setKeyBinding(first, to: "")
            services.setKeyBinding(second, to: "")
            controls.keys[number] = (key, -1)
        }
    }

    /// Draws a binding: its label, its keys in capitals, and with the cursor on it the help below
    /// (`Controls_DrawKeyBinding`).
    ///
    /// - Parameters:
    ///   - item: The binding's item.
    ///   - hasFocus: Whether it has the cursor.
    func drawKeyBinding(_ item: MenuItem, hasFocus: Bool) {
        guard ControlBinding.all.indices.contains(Int(item.identifier)) else { return }
        let label = ControlBinding.all[Int(item.identifier)].label
        let (first, second) = controls.keys[Int(item.identifier)]
        func keyName(_ key: Int32) -> [UInt8] {
            services.keyName(key).gameBytes.prefix(31).map(\.uppercasedASCII)
        }
        var keys = Array("???".utf8)
        if first != -1 {
            keys = keyName(first)
            if second != -1 { keys += Array(" or ".utf8) + keyName(second) }
        }
        let name = String(gameBytes: keys)
        let x = item.x
        let y = item.y
        if hasFocus {
            fillRectangle(
                x: Float(item.left), y: Float(item.top), width: Float(item.right - item.left + 1),
                height: Float(item.bottom - item.top + 1), colour: Self.listBar)
            drawString(
                x: x - Self.smallWidth, y: y, text: label, style: [.right, .smallFont], colour: Self.textHighlight)
            drawString(
                x: x + Self.smallWidth, y: y, text: name, style: [.smallFont, .pulse], colour: Self.textHighlight)
            if controls.isWaitingForKey {
                drawCharacter(
                    x: x, y: y, character: Int32(UInt8(ascii: "=")), style: [.centre, .blink, .smallFont],
                    colour: Self.textHighlight)
                drawString(
                    x: 320, y: 384, text: "Waiting for new key ... ESCAPE to cancel",
                    style: [.smallFont, .centre, .pulse], colour: Self.colourWhite)
            } else {
                drawCharacter(
                    x: x, y: y, character: 13, style: [.centre, .blink, .smallFont], colour: Self.textHighlight)
                // lcc folds `SCREEN_HEIGHT * 0.78` and `* 0.82` in double and truncates: 374 and 393.
                drawString(
                    x: 320, y: 374, text: "Press ENTER or CLICK to change", style: [.smallFont, .centre],
                    colour: Self.colourWhite)
                drawString(
                    x: 320, y: 393, text: "Press BACKSPACE to clear", style: [.smallFont, .centre],
                    colour: Self.colourWhite)
            }
        } else {
            let colour = item.flags.contains(.grayed) ? Self.textDisabled : Self.bindingColour
            drawString(x: x - Self.smallWidth, y: y, text: label, style: [.right, .smallFont], colour: colour)
            drawString(x: x + Self.smallWidth, y: y, text: name, style: .smallFont, colour: colour)
        }
    }

    /// Draws the help under a switch or slider with the cursor (`Controls_StatusBar`).
    func drawControlsStatusBar() {
        drawString(
            x: 320, y: 384, text: "Use Arrow Keys or CLICK to change", style: [.smallFont, .centre],
            colour: Self.colourWhite)
    }
}
