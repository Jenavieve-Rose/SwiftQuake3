// SPDX-License-Identifier: GPL-2.0-or-later

/// A key, mouse button, wheel step or controller button, with id's number (`keyNum_t`, `keycodes.h`).
///
/// Printable keys have the number of their lower-case ASCII character, and the others a constant here. This is
/// a structure and not an enumeration because scripts can bind any of the 256 numbers as `0xNN`, named or not,
/// and the bytecode menus do their own arithmetic with them.
///
/// ```swift
/// KeyCode(named: "MOUSE1") == .mouse1  // true
/// KeyCode.space.name                     // "SPACE"
/// ```
public struct KeyCode: RawRepresentable, Equatable, Hashable, Sendable {
    /// id's number for the key.
    public let rawValue: UInt8

    /// Creates a key from id's number.
    ///
    /// - Parameter rawValue: The number.
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// Creates the key of a printable character.
    ///
    /// - Parameter character: The character, in lower case for a letter.
    public init(_ character: Unicode.Scalar) { self.init(rawValue: UInt8(ascii: character)) }

    /// The tab key.
    public static let tab = KeyCode(rawValue: 9)
    /// The return key.
    public static let enter = KeyCode(rawValue: 13)
    /// The escape key.
    public static let escape = KeyCode(rawValue: 27)
    /// The space bar.
    public static let space = KeyCode(rawValue: 32)
    /// The key that deletes backwards.
    public static let backspace = KeyCode(rawValue: 127)
    /// The command key.
    public static let command = KeyCode(rawValue: 128)
    /// The caps lock key.
    public static let capsLock = KeyCode(rawValue: 129)
    /// The power key, which has no name in scripts.
    public static let power = KeyCode(rawValue: 130)
    /// The pause key.
    public static let pause = KeyCode(rawValue: 131)
    /// The up arrow.
    public static let upArrow = KeyCode(rawValue: 132)
    /// The down arrow.
    public static let downArrow = KeyCode(rawValue: 133)
    /// The left arrow.
    public static let leftArrow = KeyCode(rawValue: 134)
    /// The right arrow.
    public static let rightArrow = KeyCode(rawValue: 135)
    /// The option key, which scripts call `ALT`.
    public static let alt = KeyCode(rawValue: 136)
    /// The control key.
    public static let control = KeyCode(rawValue: 137)
    /// The shift key.
    public static let shift = KeyCode(rawValue: 138)
    /// The insert key.
    public static let insert = KeyCode(rawValue: 139)
    /// The key that deletes forwards.
    public static let delete = KeyCode(rawValue: 140)
    /// The page down key.
    public static let pageDown = KeyCode(rawValue: 141)
    /// The page up key.
    public static let pageUp = KeyCode(rawValue: 142)
    /// The home key.
    public static let home = KeyCode(rawValue: 143)
    /// The end key.
    public static let end = KeyCode(rawValue: 144)
    /// The keypad's 7, or home.
    public static let keypadHome = KeyCode(rawValue: 160)
    /// The keypad's 8, or up.
    public static let keypadUpArrow = KeyCode(rawValue: 161)
    /// The keypad's 9, or page up.
    public static let keypadPageUp = KeyCode(rawValue: 162)
    /// The keypad's 4, or left.
    public static let keypadLeftArrow = KeyCode(rawValue: 163)
    /// The keypad's 5.
    public static let keypad5 = KeyCode(rawValue: 164)
    /// The keypad's 6, or right.
    public static let keypadRightArrow = KeyCode(rawValue: 165)
    /// The keypad's 1, or end.
    public static let keypadEnd = KeyCode(rawValue: 166)
    /// The keypad's 2, or down.
    public static let keypadDownArrow = KeyCode(rawValue: 167)
    /// The keypad's 3, or page down.
    public static let keypadPageDown = KeyCode(rawValue: 168)
    /// The keypad's enter key.
    public static let keypadEnter = KeyCode(rawValue: 169)
    /// The keypad's 0, or insert.
    public static let keypadInsert = KeyCode(rawValue: 170)
    /// The keypad's point, or delete.
    public static let keypadDelete = KeyCode(rawValue: 171)
    /// The keypad's slash.
    public static let keypadSlash = KeyCode(rawValue: 172)
    /// The keypad's minus sign.
    public static let keypadMinus = KeyCode(rawValue: 173)
    /// The keypad's plus sign.
    public static let keypadPlus = KeyCode(rawValue: 174)
    /// The keypad's clear key, which scripts call `KP_NUMLOCK`.
    public static let keypadNumLock = KeyCode(rawValue: 175)
    /// The keypad's asterisk.
    public static let keypadStar = KeyCode(rawValue: 176)
    /// The keypad's equals sign.
    public static let keypadEquals = KeyCode(rawValue: 177)
    /// The left mouse button.
    public static let mouse1 = KeyCode(rawValue: 178)
    /// The right mouse button.
    public static let mouse2 = KeyCode(rawValue: 179)
    /// The middle mouse button.
    public static let mouse3 = KeyCode(rawValue: 180)
    /// The first extra mouse button.
    public static let mouse4 = KeyCode(rawValue: 181)
    /// The second extra mouse button.
    public static let mouse5 = KeyCode(rawValue: 182)
    /// One step of the mouse wheel down.
    public static let mouseWheelDown = KeyCode(rawValue: 183)
    /// One step of the mouse wheel up.
    public static let mouseWheelUp = KeyCode(rawValue: 184)

    /// The number of function keys with a number (`K_F15`).
    static let functionCount = 15
    /// The number of mouse buttons.
    static let mouseCount = 5
    /// The number of controller buttons.
    static let joystickCount = 32
    /// The number of auxiliary buttons.
    static let auxiliaryCount = 16

    /// Returns a function key.
    ///
    /// ```swift
    /// KeyCode.function(1)?.name  // "F1"
    /// ```
    ///
    /// - Parameter number: The key's number, from 1 to 15.
    /// - Returns: The key, or `nil` if id has no such key.
    public static func function(_ number: Int) -> KeyCode? { family(from: 145, count: functionCount, number) }

    /// Returns a mouse button.
    ///
    /// ```swift
    /// KeyCode.mouse(2)?.name  // "MOUSE2"
    /// ```
    ///
    /// - Parameter number: The button's number, from 1 to 5.
    /// - Returns: The button, or `nil` if id has no key for it.
    public static func mouse(_ number: Int) -> KeyCode? { family(from: 178, count: mouseCount, number) }

    /// Returns a controller button.
    ///
    /// ```swift
    /// KeyCode.joystick(1)?.name  // "JOY1"
    /// ```
    ///
    /// - Parameter number: The button's number, from 1 to 32.
    /// - Returns: The button, or `nil` if id has no key for it.
    public static func joystick(_ number: Int) -> KeyCode? { family(from: 185, count: joystickCount, number) }

    /// Returns an auxiliary button, which id used for controller axes and hats.
    ///
    /// ```swift
    /// KeyCode.auxiliary(1)?.name  // "AUX1"
    /// ```
    ///
    /// - Parameter number: The button's number, from 1 to 16.
    /// - Returns: The button, or `nil` if id has no key for it.
    public static func auxiliary(_ number: Int) -> KeyCode? { family(from: 217, count: auxiliaryCount, number) }

    /// Returns a key from a run of numbered ones.
    ///
    /// - Parameters:
    ///   - first: id's number for key 1.
    ///   - count: The number of keys in the run.
    ///   - number: The key's number, from 1.
    /// - Returns: The key, or `nil` if the number is outside the run.
    private static func family(from first: UInt8, count: Int, _ number: Int) -> KeyCode? {
        guard (1...count).contains(number) else { return nil }
        return KeyCode(rawValue: first + UInt8(number - 1))
    }
}
