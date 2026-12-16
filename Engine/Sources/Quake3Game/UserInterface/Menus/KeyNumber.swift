// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The numbers of the keys the menus test, as `vmMain` passes them (`keyNum_t`, `q3_ui/keycodes.h`).
///
/// A typed character comes as its byte with ``characterFlag`` set; every other key as its number below 256.
/// The constants are the client's `KeyCode` raw values, as `Int32` so they compare with what the module is
/// given.
///
/// ```swift
/// if key == KeyNumber.escape || key == KeyNumber.mouse2 { try popMenu() }
/// ```
enum KeyNumber {
    /// Tab (`K_TAB`).
    static let tab: Int32 = 9

    /// Enter (`K_ENTER`).
    static let enter: Int32 = 13

    /// The space bar (`K_SPACE`).
    static let space: Int32 = 32

    /// Escape (`K_ESCAPE`).
    static let escape: Int32 = 27

    /// Backspace (`K_BACKSPACE`).
    static let backspace: Int32 = 127

    /// The up arrow (`K_UPARROW`).
    static let upArrow: Int32 = 132

    /// The down arrow (`K_DOWNARROW`).
    static let downArrow: Int32 = 133

    /// The left arrow (`K_LEFTARROW`).
    static let leftArrow: Int32 = 134

    /// The right arrow (`K_RIGHTARROW`).
    static let rightArrow: Int32 = 135

    /// Control (`K_CTRL`).
    static let control: Int32 = 137

    /// Shift (`K_SHIFT`).
    static let shift: Int32 = 138

    /// Insert (`K_INS`).
    static let insert: Int32 = 139

    /// Delete (`K_DEL`).
    static let delete: Int32 = 140

    /// Page down (`K_PGDN`).
    static let pageDown: Int32 = 141

    /// Page up (`K_PGUP`).
    static let pageUp: Int32 = 142

    /// Home (`K_HOME`).
    static let home: Int32 = 143

    /// End (`K_END`).
    static let end: Int32 = 144

    /// F11, which shows the items' bounds in id's debug build (`K_F11`).
    static let f11: Int32 = 155

    /// F12, which takes a screenshot in id's debug build (`K_F12`).
    static let f12: Int32 = 156

    /// The keypad's home (`K_KP_HOME`).
    static let keypadHome: Int32 = 160

    /// The keypad's up arrow (`K_KP_UPARROW`).
    static let keypadUpArrow: Int32 = 161

    /// The keypad's page up (`K_KP_PGUP`).
    static let keypadPageUp: Int32 = 162

    /// The keypad's left arrow (`K_KP_LEFTARROW`).
    static let keypadLeftArrow: Int32 = 163

    /// The keypad's right arrow (`K_KP_RIGHTARROW`).
    static let keypadRightArrow: Int32 = 165

    /// The keypad's end (`K_KP_END`).
    static let keypadEnd: Int32 = 166

    /// The keypad's down arrow (`K_KP_DOWNARROW`).
    static let keypadDownArrow: Int32 = 167

    /// The keypad's page down (`K_KP_PGDN`).
    static let keypadPageDown: Int32 = 168

    /// The keypad's enter (`K_KP_ENTER`).
    static let keypadEnter: Int32 = 169

    /// The keypad's insert (`K_KP_INS`).
    static let keypadInsert: Int32 = 170

    /// The keypad's delete (`K_KP_DEL`).
    static let keypadDelete: Int32 = 171

    /// The left mouse button (`K_MOUSE1`).
    static let mouse1: Int32 = 178

    /// The right mouse button (`K_MOUSE2`).
    static let mouse2: Int32 = 179

    /// The middle mouse button (`K_MOUSE3`).
    static let mouse3: Int32 = 180

    /// The first joystick button (`K_JOY1`); the next three follow it.
    static let joystick1: Int32 = 185

    /// The first auxiliary button (`K_AUX1`); fifteen more follow it.
    static let auxiliary1: Int32 = 217

    /// The bit set on a typed character (`K_CHAR_FLAG`).
    static let characterFlag: Int32 = 1024

    /// The first four joystick buttons (`K_JOY1` to `K_JOY4`).
    static let firstJoystickButtons = joystick1...(joystick1 + 3)

    /// The sixteen auxiliary buttons (`K_AUX1` to `K_AUX16`).
    static let auxiliaryButtons = auxiliary1...(auxiliary1 + 15)

    /// Returns a key's number with a capital letter made small, as `tolower` in `bg_lib.c` does.
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The number, 32 more for `A` to `Z`.
    static func lowercased(_ key: Int32) -> Int32 {
        (65...90).contains(key) ? key + 32 : key
    }
}
