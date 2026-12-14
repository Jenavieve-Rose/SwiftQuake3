// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The command each key runs (`keys[].binding`, `cl_keys.c`).
///
/// A command that starts with `+` is a button: pressing the key runs it, and releasing the key runs the same
/// command with `-`, each with the key's number and the time, so the game can tell which of two keys bound to
/// one button went up. A key can be unbound (`nil`) or, after `unbind`, bound to nothing (an empty text).
///
/// ```swift
/// var bindings = KeyBindings()
/// bindings[.mouse1] = "+attack"
/// bindings.commands(for: .mouse1, isDown: false, time: 1020)  // ["-attack 178 1020\n"]
/// ```
public struct KeyBindings: Equatable, Sendable {
    /// The bindings, by key.
    private var commands: [KeyCode: String] = [:]

    /// Creates a set with every key unbound.
    public init() {}

    /// The command bound to a key, or `nil` when it never had one.
    ///
    /// - Parameter key: The key.
    public subscript(key: KeyCode) -> String? {
        get { commands[key] }
        set { commands[key] = newValue }
    }

    /// The keys bound to something, in the order of their numbers, with their commands.
    ///
    /// - Complexity: O(*n* log *n*), where *n* is the number of bound keys.
    public var all: [(key: KeyCode, command: String)] {
        commands.filter { !$0.value.isEmpty }.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { (key: $0.key, command: $0.value) }
    }

    /// Empties every binding, without making a key unbound (`Key_Unbindall_f`).
    ///
    /// ```swift
    /// bindings.clear()
    /// ```
    public mutating func clear() { commands = commands.mapValues { _ in "" } }

    /// Returns the key with the lowest number that has a command (`Key_GetKey`).
    ///
    /// ```swift
    /// let key = bindings.firstKey(boundTo: "+attack")?.name ?? "???"
    /// ```
    ///
    /// - Parameter command: The whole command, in any case.
    /// - Returns: The key, or `nil` when none has it.
    public func firstKey(boundTo command: String) -> KeyCode? {
        commands.filter { $0.value.matchesIgnoringCase(command) }.keys.min { $0.rawValue < $1.rawValue }
    }

    /// Returns the text to run when a key goes down or up (`CL_KeyEvent`, `CL_AddKeyUpCommands`).
    ///
    /// ```swift
    /// for text in bindings.commands(for: key, isDown: true, time: 1000) { host.addCommandText(text) }
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: `true` for a press or a repeat; `false` for a release.
    ///   - time: The event's time in milliseconds.
    /// - Returns: The pieces of text to add to the command buffer, in order. Nothing for an unbound key.
    public func commands(for key: KeyCode, isDown: Bool, time: Int) -> [String] {
        guard let binding = commands[key] else { return [] }
        if isDown, !binding.hasPrefix("+") { return [binding, "\n"] }
        var texts: [String] = []
        var hasButton = isDown
        for part in Self.parts(of: binding) {
            if part.hasPrefix("+") {
                let command = isDown ? part : "-" + part.dropFirst()
                texts.append("\(command) \(key.rawValue) \(time)\n")
                hasButton = true
            } else if hasButton {
                // A release also runs the plain commands that follow a button, as in id's code.
                texts += [part, "\n"]
            }
        }
        return texts
    }

    /// Splits a binding at its semicolons, quoted or not.
    ///
    /// - Parameter binding: The binding.
    /// - Returns: The parts. Whitespace after a semicolon is dropped, and so is an empty part, except the first.
    private static func parts(of binding: String) -> [String] {
        let semicolon = UInt8(ascii: ";")
        var rest = binding.gameBytes[...]
        var parts: [String] = []
        repeat {
            let part = rest.prefix { $0 != semicolon }
            parts.append(String(gameBytes: part))
            rest = rest[part.endIndex...].drop { $0 == semicolon || $0.isGameWhitespace }
        } while !rest.isEmpty
        return parts
    }
}
