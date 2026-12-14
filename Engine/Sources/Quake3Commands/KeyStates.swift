// SPDX-License-Identifier: GPL-2.0-or-later

/// Which keys are down and how often each has repeated (`qkey_t` and `anykeydown`, `cl_keys.c`).
///
/// ```swift
/// var states = KeyStates()
/// states.update(.shift, isDown: true)
/// states.modifiers.contains(.shift)  // true
/// ```
public struct KeyStates: Equatable, Sendable {
    /// One key's state.
    private struct State: Equatable, Sendable {
        /// A Boolean value that indicates whether the key is down.
        var isDown = false

        /// The number of presses since the key was last up, where more than one means it is repeating.
        var repeatCount = 0
    }

    /// The state of each key, by its number.
    private var states = [State](repeating: State(), count: 256)

    /// The number of keys held, which the player's "any key" button uses (`anykeydown`).
    ///
    /// A release without a press lowers the number too, though never below 0, as in id's code.
    public private(set) var heldCount = 0

    /// Creates a keyboard with every key up.
    public init() {}

    /// Records a press, a repeat or a release.
    ///
    /// ```swift
    /// states.update(.mouse1, isDown: true)
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: `true` for a press or a repeat; `false` for a release.
    public mutating func update(_ key: KeyCode, isDown: Bool) {
        let index = Int(key.rawValue)
        states[index].isDown = isDown
        if isDown {
            states[index].repeatCount += 1
            if states[index].repeatCount == 1 { heldCount += 1 }
        } else {
            states[index].repeatCount = 0
            heldCount = max(0, heldCount - 1)
        }
    }

    /// Changes a key's state without counting a press or a release.
    ///
    /// ```swift
    /// states.setDown(.control, false)
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: The new state.
    public mutating func setDown(_ key: KeyCode, _ isDown: Bool) { states[Int(key.rawValue)].isDown = isDown }

    /// Returns `true` if a key is down; otherwise, `false` (`Key_IsDown`).
    ///
    /// ```swift
    /// if states.isDown(.alt) { toggleFullScreen() }
    /// ```
    ///
    /// - Parameter key: The key.
    /// - Returns: `true` if it is down; otherwise, `false`.
    public func isDown(_ key: KeyCode) -> Bool { states[Int(key.rawValue)].isDown }

    /// Returns the number of presses since a key was last up.
    ///
    /// ```swift
    /// let isRepeating = states.repeatCount(of: .space) > 1
    /// ```
    ///
    /// - Parameter key: The key.
    /// - Returns: The number, 0 for a key that is up.
    public func repeatCount(of key: KeyCode) -> Int { states[Int(key.rawValue)].repeatCount }

    /// The modifier keys that are down.
    public var modifiers: KeyModifiers {
        var modifiers: KeyModifiers = []
        if isDown(.shift) { modifiers.insert(.shift) }
        if isDown(.control) { modifiers.insert(.control) }
        return modifiers
    }

    /// Releases every key (`Key_ClearStates`).
    ///
    /// The caller runs each key's release binding, so a held button doesn't keep the player moving after the
    /// window loses the keyboard.
    ///
    /// ```swift
    /// for key in states.releaseAll() { host.runBinding(of: key, isDown: false, time: 0) }
    /// ```
    ///
    /// - Returns: The keys that were down, in the order of their numbers.
    public mutating func releaseAll() -> [KeyCode] {
        let held = (UInt8.min...UInt8.max).map(KeyCode.init(rawValue:)).filter(isDown)
        self = KeyStates()
        return held
    }
}

/// The modifier keys that change what editing keys do.
///
/// ```swift
/// field.press(.insert, modifiers: .shift)  // .paste
/// ```
public struct KeyModifiers: OptionSet, Equatable, Sendable {
    /// The modifiers as bits.
    public let rawValue: UInt8

    /// Creates modifiers from bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// A shift key.
    public static let shift = KeyModifiers(rawValue: 1)

    /// A control key.
    public static let control = KeyModifiers(rawValue: 2)
}

/// The parts of the game that take key presses before the bindings do (`KEYCATCH_*`, `q_shared.h`).
///
/// When several are set, the console comes first, then the menus, the game module and the chat line. The
/// bytecode modules read and write these as a number, so the bits are id's.
///
/// ```swift
/// if catchers.isEmpty { host.runBinding(of: key, isDown: true, time: time) }
/// ```
public struct KeyCatchers: OptionSet, Equatable, Sendable {
    /// The catchers as id's bits.
    public let rawValue: Int32

    /// Creates catchers from id's bits.
    ///
    /// - Parameter rawValue: The bits. Unknown ones are kept.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The console is down (`KEYCATCH_CONSOLE`).
    public static let console = KeyCatchers(rawValue: 1)

    /// A menu is open (`KEYCATCH_UI`).
    public static let userInterface = KeyCatchers(rawValue: 2)

    /// The player is typing a chat message (`KEYCATCH_MESSAGE`).
    public static let message = KeyCatchers(rawValue: 4)

    /// The game module shows something of its own, such as a scoreboard with a cursor (`KEYCATCH_CGAME`).
    public static let game = KeyCatchers(rawValue: 8)
}
