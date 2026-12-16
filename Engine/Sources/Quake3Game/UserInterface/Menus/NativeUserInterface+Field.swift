// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Drawing and editing a menu's text fields (`ui_mfield.c`).
extension NativeUserInterface {
    /// The character of the insert cursor (10) and of the overwrite cursor (11) in the fixed-width font.
    static let fieldCursorCharacters: (insert: Int32, overwrite: Int32) = (10, 11)

    /// Draws the part of a field's text that fits, scrolled to show its cursor, and the blinking cursor when
    /// the style pulses (`MField_Draw`).
    ///
    /// - Parameters:
    ///   - field: The field; its scroll is moved back when the text got shorter.
    ///   - x: Where the text is aligned, in the layout.
    ///   - y: The top, in the layout.
    ///   - style: The text's style; ``TextStyle/pulse`` means the field has the cursor.
    ///   - colour: The colour.
    func drawFieldText(_ field: inout MenuField, x: Int32, y: Int32, style: TextStyle, colour: SIMD4<Float>) {
        var drawLength = field.widthInCharacters
        let length = field.length + 1
        var prestep: Int32 = 0
        if length > drawLength {
            if field.scroll + drawLength > length {
                field.scroll = max(length - drawLength, 0)
            }
            prestep = field.scroll
        }
        if prestep + drawLength > length {
            drawLength = length - prestep
        }
        let terminated = field.bytes + [0]
        let start = Int(min(max(prestep, 0), length))
        let end = Int(min(max(prestep + drawLength, Int32(start)), length))
        let shown = Array(terminated[start..<end].prefix { $0 != 0 })
        drawString(x: x, y: y, text: String(gameBytes: shown), style: style, colour: colour)
        guard style.contains(.pulse) else { return }
        let cursor =
            services.isOverstriking ? Self.fieldCursorCharacters.overwrite : Self.fieldCursorCharacters.insert
        var cursorStyle = style
        cursorStyle.remove(.pulse)
        cursorStyle.insert(.blink)
        let width: Int32
        if cursorStyle.contains(.smallFont) {
            width = Self.smallWidth
        } else if cursorStyle.contains(.giantFont) {
            width = NativeClientGame.giantCharacterWidth
        } else {
            width = Self.bigSize
        }
        var left = x
        if cursorStyle.contains(.centre) {
            left -= Int32(shown.count) * width / 2
        } else if cursorStyle.contains(.right) {
            left -= Int32(shown.count) * width
        }
        cursorStyle.remove([.centre, .right])
        drawCharacter(
            x: left + (field.cursor - prestep) * width, y: y, character: cursor, style: cursorStyle, colour: colour)
    }

    /// Draws an edit field: the bar and arrow while it has the cursor, its label and its text
    /// (`MenuField_Draw`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    ///   - hasFocus: Whether it has the cursor.
    mutating func drawField(menu: MenuIdentifier, index: Int, hasFocus: Bool) {
        guard var item = item(menu, index) else { return }
        let isSmall = item.flags.contains(.smallFont)
        let width = isSmall ? Self.smallWidth : Self.bigSize
        var style: TextStyle = isSmall ? .smallFont : .bigFont
        if hasFocus { style.insert(.pulse) }
        let colour: SIMD4<Float>
        if item.flags.contains(.grayed) {
            colour = Self.textDisabled
        } else if hasFocus {
            colour = Self.textHighlight
        } else {
            colour = Self.textNormal
        }
        if hasFocus {
            fillRectangle(
                x: Float(item.left), y: Float(item.top), width: Float(item.right - item.left + 1),
                height: Float(item.bottom - item.top + 1), colour: Self.listBar)
            drawCharacter(
                x: item.x, y: item.y, character: Self.cursorCharacter, style: style.union([.centre, .blink]),
                colour: colour)
        }
        if let name = item.name {
            drawString(x: item.x - width, y: item.y, text: name, style: style.union(.right), colour: colour)
        }
        drawFieldText(&item.field, x: item.x + width, y: item.y, style: style, colour: colour)
        store(item, in: menu, at: index)
    }

    /// Takes a key for an edit field: enter moves on as tab does, typed characters go in, and editing keys
    /// edit (`MenuField_Key`).
    ///
    /// - Parameters:
    ///   - field: The field's item.
    ///   - key: The key; enter and the first four joystick buttons become tab.
    /// - Returns: The buzz sound when a letter is typed in a field of digits; otherwise 0, so the menu goes on
    ///   with the key.
    func fieldKey(_ field: inout MenuItem, key: inout Int32) -> Int32 {
        switch key {
        case KeyNumber.keypadEnter, KeyNumber.enter, KeyNumber.firstJoystickButtons:
            key = KeyNumber.tab
        case KeyNumber.tab, KeyNumber.keypadDownArrow, KeyNumber.downArrow, KeyNumber.keypadUpArrow,
            KeyNumber.upArrow:
            break
        default:
            guard key & KeyNumber.characterFlag != 0 else {
                field.field.keyDown(key, services: services)
                break
            }
            var character = key & ~KeyNumber.characterFlag
            let isLower = (97...122).contains(character)
            let isUpper = (65...90).contains(character)
            if field.flags.contains(.upperCase), isLower {
                character -= 32
            } else if field.flags.contains(.lowerCase), isUpper {
                character += 32
            } else if field.flags.contains(.numbersOnly), isLower || isUpper {
                return media.buzzSound
            }
            field.field.type(character, services: services)
        }
        return 0
    }
}
