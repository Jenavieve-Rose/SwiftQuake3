// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the tab key makes of the line being typed (`Field_CompleteCommand`, `common.c`).
///
/// The line's first word is completed from the names of commands and variables. One match completes it; with
/// several, the part they share is filled in and ``listing`` shows them.
///
/// ```swift
/// let completion = CommandCompletion(of: "cg_fo", names: ["cg_fov", "cg_draw2D"])
/// completion?.text  // "\cg_fov "
/// ```
public struct CommandCompletion: Equatable, Sendable {
    /// The completed line, which starts with a backslash and fits an ``EditField``.
    public let text: String

    /// The position of the cursor in the line.
    public let cursor: Int

    /// The line and the matching names for the console to print, or an empty text when only one name matches.
    public let listing: String

    /// Completes a line, or gives `nil` when it is blank or nothing matches.
    ///
    /// - Parameters:
    ///   - line: The line, with or without a slash or backslash in front.
    ///   - names: The names to choose from: the commands, then the variables, each with the newest first.
    public init?(of line: String, names: [String]) {
        let arguments = CommandArguments(tokenizing: line)
        var typed = arguments[0].gameBytes[...]
        if typed.first == UInt8(ascii: "\\") || typed.first == UInt8(ascii: "/") { typed.removeFirst() }
        let matches = names.filter { Self.hasPrefix($0.gameBytes, Array(typed)) }
        guard !typed.isEmpty, let shared = Self.sharedPrefix(of: matches) else { return nil }

        let rest = Self.text(after: Array(typed), in: line.gameBytes)
        let completed = ([UInt8(ascii: "\\")] + shared).prefix(EditField.maximumLength)
        let isSingleWord = matches.count == 1 && arguments.count == 1
        let bytes = (completed + (isSingleWord ? [UInt8(ascii: " ")] : rest)).prefix(EditField.maximumLength)
        text = String(gameBytes: bytes)
        if matches.count == 1 {
            cursor = bytes.count
            listing = ""
        } else {
            cursor = completed.count
            let rows = names.filter { Self.hasPrefix($0.gameBytes, shared) }.map { "    \($0)\n" }
            listing = "]\(text)\n" + rows.joined()
        }
    }

    /// Returns `true` if a name starts with some bytes in any case; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - prefix: The bytes to look for.
    /// - Returns: `true` if the name starts with them; otherwise, `false`.
    private static func hasPrefix(_ name: [UInt8], _ prefix: [UInt8]) -> Bool {
        name.starts(with: prefix) { $0.lowercasedASCII == $1.lowercasedASCII }
    }

    /// Returns the start that names share (`FindMatches`).
    ///
    /// id compares each name only over its own length, so a name that is the start of an earlier one doesn't
    /// shorten the result: `order_ab` after `order_abc` gives `order_abc`.
    ///
    /// - Parameter names: The matching names, in order.
    /// - Returns: The shared bytes, in the case of the first name, or `nil` when there are no names.
    private static func sharedPrefix(of names: [String]) -> [UInt8]? {
        guard var shared = names.first?.gameBytes else { return nil }
        for name in names.dropFirst() {
            if let difference = zip(shared, name.gameBytes).enumerated().first(where: {
                $0.element.0.lowercasedASCII != $0.element.1.lowercasedASCII
            }) {
                shared = Array(shared.prefix(difference.offset))
            }
        }
        return shared
    }

    /// Returns what follows the first occurrence of the typed word (`ConcatRemaining`).
    ///
    /// - Parameters:
    ///   - word: The word, which is always somewhere in the line.
    ///   - line: The line.
    /// - Returns: The bytes after the word, quotes and spaces included.
    private static func text(after word: [UInt8], in line: [UInt8]) -> [UInt8] {
        for start in line.indices where line[start...].starts(with: word) {
            return Array(line[(start + word.count)...])
        }
        return []
    }
}
