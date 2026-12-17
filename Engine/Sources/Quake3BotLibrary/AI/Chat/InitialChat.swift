// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`bot_chattype_t`, `bot_chat_t`, `BotLoadInitialChat`)

import Foundation
import Quake3Foundation

/// The lines a bot starts a chat with, by the kind of moment, from one `chat "name" { ... }` block of a bot's
/// chat file (`bot_chat_t`).
///
/// The library reads one when a bot's chat file is loaded (``read(_:from:)``) and keeps it, shared by every bot
/// with the same file and name, until the chat code shuts down. Choosing a line marks it, so another bot with the
/// same chat avoids it too for a while.
///
/// ```swift
/// guard var source = precompiler.loadSource("bots/sarge_t.c") else { return }
/// let chat = InitialChat.read("sarge", from: &source)
/// ```
struct InitialChat: Sendable, Equatable {
    /// One kind of moment and its lines (`bot_chattype_t`).
    struct Kind: Sendable, Equatable {
        /// The kind's name, such as `game_enter`, at most 32 bytes (`name`).
        var name: [UInt8]

        /// The lines, the last in the file first.
        var lines: [ChatLine]
    }

    /// The longest kind name kept, in bytes (`MAX_CHATTYPE_NAME`).
    static let nameCapacity = 32

    /// The kinds, the last in the file first (`types`).
    var kinds: [Kind] = []

    /// A Boolean value that indicates whether the file held a block of the chat's name.
    var isFound = false

    /// Returns the chat of one name in a chat file, or `nil` after a mistake, which the precompiler reports (one
    /// pass of `BotLoadInitialChat`).
    ///
    /// The file is a list of `chat "name" { type "kind" { line; line; ... } ... }` blocks. The block whose name is
    /// `name`, compared without case, is read; the others are skipped by counting braces. A file without such a
    /// block gives a chat whose ``isFound`` is `false`.
    ///
    /// - Parameters:
    ///   - name: The chat's name.
    ///   - source: The file, read to its end.
    /// - Returns: The chat, or `nil`.
    static func read(_ name: String, from source: inout PrecompilerSource) -> InitialChat? {
        var chat = InitialChat()
        var token = ScriptToken()
        while source.readToken(into: &token) {
            guard token.text == "chat" else {
                source.error("unknown definition \(token.text)\n")
                return nil
            }
            guard source.expectToken(of: .string, subtype: 0, into: &token) else { return nil }
            let blockName = token.text.withoutDoubleQuotes
            guard source.expectToken("{") else { return nil }
            if blockName.compareIgnoringCase(name) == .orderedSame {
                chat.isFound = true
                guard chat.readKinds(from: &source) else { return nil }
            } else {
                var depth = 1
                while depth > 0 {
                    guard source.expectAnyToken(into: &token) else { return nil }
                    if token.text == "{" {
                        depth += 1
                    } else if token.text == "}" {
                        depth -= 1
                    }
                }
            }
        }
        return chat
    }

    /// Reads the kinds of the chat's block, up to its closing brace.
    ///
    /// - Parameter source: The file, after the block's opening brace.
    /// - Returns: `true` if the block was read without a mistake; otherwise, `false`.
    private mutating func readKinds(from source: inout PrecompilerSource) -> Bool {
        var token = ScriptToken()
        while true {
            guard source.expectAnyToken(into: &token) else { return false }
            if token.text == "}" { return true }
            guard token.text == "type" else {
                source.error("expected type found \(token.text)\n")
                return false
            }
            guard source.expectToken(of: .string, subtype: 0, into: &token), source.expectToken("{") else {
                return false
            }
            var kind = Kind(name: Array(token.text.withoutDoubleQuotes.gameBytes.prefix(Self.nameCapacity)), lines: [])
            while !source.checkToken("}") {
                guard let line = ChatLineReader.read(from: &source) else { return false }
                kind.lines.insert(ChatLine(text: line), at: 0)
            }
            kinds.insert(kind, at: 0)
        }
    }

    /// Returns the index of the first kind with a name, compared without case, or `nil`.
    ///
    /// - Parameter name: The kind's name.
    /// - Returns: The index in ``kinds``.
    func kindIndex(named name: String) -> Int? {
        kinds.firstIndex { String(gameBytes: $0.name).compareIgnoringCase(name) == .orderedSame }
    }
}
