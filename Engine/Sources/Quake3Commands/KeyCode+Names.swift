// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The names scripts use for keys (`keynames`, `cl_keys.c`).
extension KeyCode {
    /// Creates the key with a name, or gives `nil` when there is none (`Key_StringToKeynum`).
    ///
    /// A single character is its own key, even one that can't be typed unshifted. `0xNN`, with lower-case
    /// digits, is the key with that number; a digit that isn't one counts as 0. Other names match in any case.
    ///
    /// - Parameter name: The name.
    public init?(named name: String) {
        let bytes = name.gameBytes
        if bytes.count == 1 {
            self.init(rawValue: bytes[0])
        } else if bytes.count == 4, bytes.starts(with: [UInt8(ascii: "0"), UInt8(ascii: "x")]) {
            self.init(rawValue: Self.digitValue(bytes[2]) << 4 | Self.digitValue(bytes[3]))
        } else if let key = Self.names.first(where: { $0.name.matchesIgnoringCase(name) })?.key {
            self = key
        } else {
            return nil
        }
    }

    /// The name that scripts and the configuration use (`Key_KeynumToString`).
    ///
    /// - Complexity: O(*n*), where *n* is the number of named keys.
    public var name: String {
        let hasOwnCharacter = (33...126).contains(rawValue) && self != KeyCode("\"") && self != KeyCode(";")
        if hasOwnCharacter { return String(gameBytes: [rawValue]) }
        if let name = Self.names.first(where: { $0.key == self })?.name { return name }
        let digits = String(rawValue, radix: 16)
        return (digits.count == 1 ? "0x0" : "0x") + digits
    }

    /// Returns the value of a lower-case hexadecimal digit.
    ///
    /// - Parameter digit: The digit's character.
    /// - Returns: The value, or 0 for any other character.
    private static func digitValue(_ digit: UInt8) -> UInt8 {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
        default: 0
        }
    }

    /// The names that are not a single character, with their keys.
    ///
    /// F13 to F15 and the power key have numbers but no names.
    private static let names: [(name: String, key: KeyCode)] =
        [
            ("TAB", .tab), ("ENTER", .enter), ("ESCAPE", .escape), ("SPACE", .space), ("BACKSPACE", .backspace),
            ("UPARROW", .upArrow), ("DOWNARROW", .downArrow), ("LEFTARROW", .leftArrow),
            ("RIGHTARROW", .rightArrow), ("ALT", .alt), ("CTRL", .control), ("SHIFT", .shift),
            ("COMMAND", .command), ("CAPSLOCK", .capsLock), ("INS", .insert), ("DEL", .delete),
            ("PGDN", .pageDown), ("PGUP", .pageUp), ("HOME", .home), ("END", .end),
            ("MWHEELUP", .mouseWheelUp), ("MWHEELDOWN", .mouseWheelDown),
            ("KP_HOME", .keypadHome), ("KP_UPARROW", .keypadUpArrow), ("KP_PGUP", .keypadPageUp),
            ("KP_LEFTARROW", .keypadLeftArrow), ("KP_5", .keypad5), ("KP_RIGHTARROW", .keypadRightArrow),
            ("KP_END", .keypadEnd), ("KP_DOWNARROW", .keypadDownArrow), ("KP_PGDN", .keypadPageDown),
            ("KP_ENTER", .keypadEnter), ("KP_INS", .keypadInsert), ("KP_DEL", .keypadDelete),
            ("KP_SLASH", .keypadSlash), ("KP_MINUS", .keypadMinus), ("KP_PLUS", .keypadPlus),
            ("KP_NUMLOCK", .keypadNumLock), ("KP_STAR", .keypadStar), ("KP_EQUALS", .keypadEquals),
            // A raw semicolon would end the command.
            ("PAUSE", .pause), ("SEMICOLON", KeyCode(";")),
        ]
        + (1...12).compactMap { number in KeyCode.function(number).map { ("F\(number)", $0) } }
        + (1...mouseCount).compactMap { number in KeyCode.mouse(number).map { ("MOUSE\(number)", $0) } }
        + (1...joystickCount).compactMap { number in KeyCode.joystick(number).map { ("JOY\(number)", $0) } }
        + (1...auxiliaryCount).compactMap { number in KeyCode.auxiliary(number).map { ("AUX\(number)", $0) } }
}
