// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands

/// The Mac keyboard's keys as the engine's key codes (13.3), by the virtual key codes `NSEvent.keyCode` gives.
///
/// Virtual key codes name a key's place on the keyboard, not the character it types, so the bindings stay where
/// the player's fingers are on any layout: the key left of `S` is always `a`. What the key types reaches the
/// console and the menus separately, as ``SystemEvent/Kind/character(_:)``. The table follows the keys of
/// `keycodes.h` and id's own Mac port (`macosx_input.m`): the keypad's digits are its arrows and navigation keys,
/// Help is Insert, and both Command keys are ``KeyCode/command``.
///
/// Modifier keys send no key events of their own; AppKit reports them through the modifier flags, so
/// ``isModifierDown(_:flags:)`` says whether a modifier is now down.
///
/// ```swift
/// if let key = MacKeyboard.keyCode(forVirtualKey: event.keyCode) {
///     link.post(SystemEvent(time: link.milliseconds(), kind: .key(key, isDown: true)))
/// }
/// ```
public enum MacKeyboard {
    /// The engine's key codes by virtual key code (`kVK_…` in `HIToolbox/Events.h`).
    static let keys: [UInt16: KeyCode] = {
        var keys: [UInt16: KeyCode] = [:]
        let printable: [(UInt16, Unicode.Scalar)] = [
            (0x00, "a"), (0x01, "s"), (0x02, "d"), (0x03, "f"), (0x04, "h"), (0x05, "g"), (0x06, "z"), (0x07, "x"),
            (0x08, "c"), (0x09, "v"), (0x0A, "`"), (0x0B, "b"), (0x0C, "q"), (0x0D, "w"), (0x0E, "e"), (0x0F, "r"),
            (0x10, "y"), (0x11, "t"), (0x12, "1"), (0x13, "2"), (0x14, "3"), (0x15, "4"), (0x16, "6"), (0x17, "5"),
            (0x18, "="), (0x19, "9"), (0x1A, "7"), (0x1B, "-"), (0x1C, "8"), (0x1D, "0"), (0x1E, "]"), (0x1F, "o"),
            (0x20, "u"), (0x21, "["), (0x22, "i"), (0x23, "p"), (0x25, "l"), (0x26, "j"), (0x27, "'"), (0x28, "k"),
            (0x29, ";"), (0x2A, "\\"), (0x2B, ","), (0x2C, "/"), (0x2D, "n"), (0x2E, "m"), (0x2F, "."), (0x32, "`"),
        ]
        for (virtualKey, character) in printable { keys[virtualKey] = KeyCode(character) }
        let named: [(UInt16, KeyCode)] = [
            (0x24, .enter), (0x30, .tab), (0x31, .space), (0x33, .backspace), (0x35, .escape),
            (0x36, .command), (0x37, .command), (0x38, .shift), (0x3C, .shift), (0x39, .capsLock),
            (0x3A, .alt), (0x3D, .alt), (0x3B, .control), (0x3E, .control),
            (0x72, .insert), (0x73, .home), (0x74, .pageUp), (0x75, .delete), (0x77, .end), (0x79, .pageDown),
            (0x7B, .leftArrow), (0x7C, .rightArrow), (0x7D, .downArrow), (0x7E, .upArrow),
            (0x41, .keypadDelete), (0x43, .keypadStar), (0x45, .keypadPlus), (0x47, .keypadNumLock),
            (0x4B, .keypadSlash), (0x4C, .keypadEnter), (0x4E, .keypadMinus), (0x51, .keypadEquals),
            (0x52, .keypadInsert), (0x53, .keypadEnd), (0x54, .keypadDownArrow), (0x55, .keypadPageDown),
            (0x56, .keypadLeftArrow), (0x57, .keypad5), (0x58, .keypadRightArrow), (0x59, .keypadHome),
            (0x5B, .keypadUpArrow), (0x5C, .keypadPageUp),
        ]
        for (virtualKey, key) in named { keys[virtualKey] = key }
        let functionKeys: [UInt16] = [
            0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F, 0x69, 0x6B, 0x71,
        ]
        for (index, virtualKey) in functionKeys.enumerated() { keys[virtualKey] = KeyCode.function(index + 1) }
        return keys
    }()

    /// The bits of `NSEvent.ModifierFlags` that say each modifier key is down, by key code.
    ///
    /// Caps Lock's bit says the lock is on: the key goes down when it turns on and up when it turns off.
    static let modifierBits: [KeyCode: UInt] = [
        .capsLock: 1 << 16, .shift: 1 << 17, .control: 1 << 18, .alt: 1 << 19, .command: 1 << 20,
    ]

    /// Returns the engine's key for a key on the Mac keyboard, or `nil` for a key the engine doesn't have.
    ///
    /// ```swift
    /// MacKeyboard.keyCode(forVirtualKey: 0x0D)  // KeyCode("w")
    /// MacKeyboard.keyCode(forVirtualKey: 0x7A)  // KeyCode.function(1)
    /// ```
    ///
    /// - Parameter virtualKey: The key's virtual key code, as `NSEvent.keyCode` gives it.
    /// - Returns: The key code, or `nil` for a key such as Fn or the volume keys.
    public static func keyCode(forVirtualKey virtualKey: UInt16) -> KeyCode? { keys[virtualKey] }

    /// Returns `true` if the flags of a modifier-key event say that the modifier is now down; otherwise, `false`.
    ///
    /// The flags say whether any key of a kind is down, so with both Shift keys held, letting go of one reads
    /// as still down; ``HeldKeys`` sends the release when the flags clear.
    ///
    /// - Parameters:
    ///   - key: The modifier, as ``keyCode(forVirtualKey:)`` gave it.
    ///   - flags: The event's `modifierFlags.rawValue`.
    /// - Returns: Whether the modifier is down, and `false` for a key that isn't a modifier.
    public static func isModifierDown(_ key: KeyCode, flags: UInt) -> Bool {
        guard let bit = modifierBits[key] else { return false }
        return flags & bit != 0
    }

    /// Returns `true` if a key is a modifier, which AppKit reports through flags; otherwise, `false`.
    ///
    /// - Parameter key: The key.
    /// - Returns: Whether the key is Caps Lock, Shift, Control, Option or Command.
    public static func isModifier(_ key: KeyCode) -> Bool { modifierBits[key] != nil }
}
