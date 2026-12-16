// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands

/// The keys and buttons the player holds down, so that none stays down when the window loses focus (13.3).
///
/// The game view tells it each press and release before posting them. When the window stops being the key
/// window, or the pointer is let go for the console or a menu, AppKit sends no more releases for keys held then,
/// so ``releaseAll()`` gives the releases to post: without them a held `+forward` would keep running
/// (`IN_DeactivateMouse` and `Sys_SendKeyEvents` lose focus the same way in id's ports). Repeated presses of a
/// held key are let through, as id's key repeat is.
///
/// ```swift
/// var held = HeldKeys()
/// held.record(.upArrow, isDown: true)
/// for key in held.releaseAll() { post(.key(key, isDown: false)) }
/// ```
public struct HeldKeys: Equatable, Sendable {
    /// The keys down now.
    public private(set) var keys: Set<KeyCode> = []

    /// Creates a record with no keys down.
    public init() {}

    /// Records a key going down or up.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: Whether it went down.
    public mutating func record(_ key: KeyCode, isDown: Bool) {
        if isDown { keys.insert(key) } else { keys.remove(key) }
    }

    /// Returns `true` if a key is down; otherwise, `false`.
    ///
    /// - Parameter key: The key.
    /// - Returns: Whether the key went down and hasn't come up.
    public func isDown(_ key: KeyCode) -> Bool { keys.contains(key) }

    /// Forgets every held key and returns them, in key order, for their releases to be posted.
    ///
    /// - Returns: The keys that were down.
    public mutating func releaseAll() -> [KeyCode] {
        defer { keys = [] }
        return keys.sorted { $0.rawValue < $1.rawValue }
    }
}
