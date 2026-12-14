// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The last lines entered at the console, to go back to (`historyEditLines`, `cl_keys.c`).
///
/// ```swift
/// var history = CommandHistory(visibleWidth: 78)
/// history.append(field)
/// field = history.recall(.upArrow, modifiers: []) ?? field
/// ```
public struct CommandHistory: Equatable, Sendable {
    /// The number of lines kept (`COMMAND_HISTORY`, `keys.h`).
    public static let capacity = 32

    /// The lines, each at the remainder of its number by the capacity.
    ///
    /// Those never entered are blank.
    private var lines: [EditField]

    /// The number of lines entered so far, which is the number the next one gets.
    private var nextLine = 0

    /// The number of the line being shown, which is `nextLine` when none is.
    private var shownLine = 0

    /// Creates a history of blank lines.
    ///
    /// - Parameter visibleWidth: The console's width in characters, which recalled lines take.
    public init(visibleWidth: Int) {
        lines = Array(repeating: EditField(visibleWidth: visibleWidth), count: Self.capacity)
    }

    /// Adds a line, over the oldest one when there are 32.
    ///
    /// ```swift
    /// history.append(field)
    /// ```
    ///
    /// - Parameter line: The line, with its cursor and scroll position.
    public mutating func append(_ line: EditField) {
        lines[nextLine % Self.capacity] = line
        nextLine += 1
        shownLine = nextLine
    }

    /// Returns the line that a history key goes to (`Console_Key`).
    ///
    /// The up arrow, ctrl-P and shift with the wheel go back; the down arrow, ctrl-N and the wheel go forward.
    /// Going forward from the newest line gives a blank one, or the oldest once there are more than 32.
    ///
    /// ```swift
    /// if let line = history.recall(key, modifiers: states.modifiers) { field = line }
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - modifiers: The modifier keys that are down.
    /// - Returns: The line to show, or `nil` when the key isn't a history key or there is nothing newer.
    public mutating func recall(_ key: KeyCode, modifiers: KeyModifiers) -> EditField? {
        let controlLetter = modifiers.contains(.control) ? key.rawValue.lowercasedASCII : 0
        switch key {
        case .upArrow, .keypadUpArrow,
            .mouseWheelUp where modifiers.contains(.shift),
            _ where controlLetter == UInt8(ascii: "p"):
            if nextLine - shownLine < Self.capacity, shownLine > 0 { shownLine -= 1 }
        case .downArrow, .keypadDownArrow,
            .mouseWheelDown where modifiers.contains(.shift),
            _ where controlLetter == UInt8(ascii: "n"):
            if shownLine == nextLine { return nil }
            shownLine += 1
        default: return nil
        }
        return lines[shownLine % Self.capacity]
    }
}
