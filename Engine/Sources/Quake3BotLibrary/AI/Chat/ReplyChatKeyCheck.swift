// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotCheckValidReplyChatKeySet`)

import Quake3Foundation

/// The warnings id's reader gives for a reply chat whose keys can't work together (`BotCheckValidReplyChatKeySet`).
enum ReplyChatKeyCheck {
    /// Warns, through the source, about a reply chat's keys that can't all be met or could give bad variables.
    ///
    /// - A word that must be there (`&`) where a match key leaves no room for it.
    /// - A word that must not be there (`!`) inside another key's word or a match key's text.
    /// - Keys that all have a prefix, so none can make the reply fit.
    /// - A match key's variables with a word key beside them, so a line could use variables of no match.
    ///
    /// - Parameters:
    ///   - keys: The keys, the last in the file first.
    ///   - source: The file, which takes the warnings with its line.
    static func check(_ keys: [ReplyChatKey], in source: inout PrecompilerSource) {
        var allPrefixed = true
        var hasVariables = false
        var hasString = false
        for (index, key) in keys.enumerated() {
            if key.flags.isDisjoint(with: [.and, .not]) {
                allPrefixed = false
                if key.flags.contains(.variables) {
                    if key.pieces.contains(where: { if case .variable = $0 { true } else { false } }) {
                        hasVariables = true
                    }
                } else if key.flags.contains(.string) {
                    hasString = true
                }
            } else if key.flags.contains(.and) && key.flags.contains(.string) {
                for (otherIndex, other) in keys.enumerated() where otherIndex != index {
                    if other.flags.contains(.not) || !other.flags.contains(.variables) { continue }
                    if !leavesRoom(for: key.text, in: other.pieces) {
                        source.warning(
                            "one of the match templates does not leave space for the key \(text(key.text)) with the "
                                + "& prefix")
                    }
                }
            }
            if key.flags.contains(.not) && key.flags.contains(.string) {
                checkExcluded(key, at: index, among: keys, in: &source)
            }
        }
        if allPrefixed { source.warning("all keys have a & or ! prefix") }
        if hasVariables && hasString {
            source.warning(
                "variables from the match template(s) could be invalid when outputting one of the chat messages")
        }
    }

    /// Returns `true` if match pieces reach a variable, or a text that holds a word, before their end; otherwise,
    /// `false`.
    ///
    /// - Parameters:
    ///   - word: The word that must be there.
    ///   - pieces: The match key's pieces.
    /// - Returns: Whether the pieces leave room for the word.
    private static func leavesRoom(for word: [UInt8], in pieces: [ChatMatchPiece]) -> Bool {
        for piece in pieces {
            switch piece {
            case .strings(let strings):
                if strings.contains(where: { ChatText.contains($0, word, caseSensitive: false) != -1 }) { return true }
            case .variable: return true
            }
        }
        return false
    }

    /// Warns when a word that must not be there is inside another key's word or a match key's text.
    ///
    /// - Parameters:
    ///   - key: The `!` key.
    ///   - index: Its place among the keys.
    ///   - keys: All the keys.
    ///   - source: The file, which takes the warnings.
    private static func checkExcluded(
        _ key: ReplyChatKey, at index: Int, among keys: [ReplyChatKey], in source: inout PrecompilerSource
    ) {
        for (otherIndex, other) in keys.enumerated() where otherIndex != index && !other.flags.contains(.not) {
            if other.flags.contains(.string) {
                if ChatText.contains(other.text, key.text, caseSensitive: false) != -1 {
                    source.warning("the key \(text(key.text)) with prefix ! is inside the key \(text(other.text))")
                }
            } else if other.flags.contains(.variables) {
                for case .strings(let strings) in other.pieces {
                    for string in strings where ChatText.contains(string, key.text, caseSensitive: false) != -1 {
                        source.warning(
                            "the key \(text(key.text)) with prefix ! is inside the match template string "
                                + text(string))
                    }
                }
            }
        }
    }

    /// Returns bytes as game text.
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: The text.
    private static func text(_ bytes: [UInt8]) -> String { String(gameBytes: bytes) }
}
