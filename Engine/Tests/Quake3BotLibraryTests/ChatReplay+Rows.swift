// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3Foundation
import Quake3TestSupport
@testable import Quake3BotLibrary

/// The rows `Reference/id/bots_chat.c` writes for what the chat code holds, and the conversions of its fields.
extension ChatReplay {
    /// Writes the synonyms, random strings, match templates and reply chats, in the order id's lists hold them
    /// (`Dump` in `bots_chat.c`).
    mutating func writeDump() {
        let chat = library.chat
        for list in chat.synonyms.lists {
            write("synonyms", String(list.context), list.totalWeight.bitPattern.eightHexadecimalDigits)
            for synonym in list.synonyms {
                write("synonym", synonym.weight.bitPattern.eightHexadecimalDigits, String(gameBytes: synonym.text))
            }
        }
        for list in chat.randomStrings.lists {
            write("random", String(gameBytes: list.name), String(list.lines.count))
            for line in list.lines { write("string", String(gameBytes: line)) }
        }
        for template in chat.templates {
            write("template", String(template.context), String(template.type), String(template.subtype))
            writePieces(template.pieces)
        }
        for reply in chat.replyChats {
            write("reply", reply.priority.bitPattern.eightHexadecimalDigits, String(reply.lines.count))
            for key in reply.keys {
                let hasText = !key.flags.isDisjoint(with: [.string, .botNames])
                write("key", String(key.flags.rawValue), hasText ? String(gameBytes: key.text) : "-")
                writePieces(key.pieces)
            }
            writeLines(reply.lines)
        }
    }

    /// Writes a state's chat, a `type` row and its lines for each kind, or `chat -` for a state without one
    /// (`WriteChat`).
    ///
    /// - Parameter field: The state's handle as the step gives it.
    mutating func writeChat(of field: String) {
        guard let index = Self.stateIndex(field), let chatIndex = library.chat.states[index]?.chat,
            let chat = library.chat.chats[chatIndex]
        else {
            write("chat", "-")
            return
        }
        for kind in chat.kinds {
            write("type", String(gameBytes: kind.name), String(kind.lines.count))
            writeLines(kind.lines)
        }
    }

    /// Writes the last match and the text of each of its variables in a 1024-byte buffer (`WriteMatch`).
    ///
    /// - Parameter found: Whether a template fit.
    mutating func writeMatch(found: Bool) {
        write(
            "match", found ? "1" : "0", String(lastMatch.type), String(lastMatch.subtype),
            String(gameBytes: ChatText.string(lastMatch.text)))
        for (index, variable) in lastMatch.variables.enumerated() {
            let text = library.matchVariable(lastMatch, Int32(index), capacity: 1024, world: world)
            write("variable", String(variable.offset), String(variable.length), text)
        }
    }

    /// Writes a state's line as it is, tildes and escapes included, or `-` for a state that isn't valid
    /// (`WriteMessage`).
    ///
    /// - Parameter field: The state's handle as the step gives it.
    mutating func writeMessage(of field: String) {
        guard let index = Self.stateIndex(field), let state = library.chat.states[index] else {
            write("message", "-")
            return
        }
        write("message", String(gameBytes: ChatText.string(state.message)))
    }

    /// Writes the pieces of a template or key: `piece variable <n>`, or `piece string` and the alternatives.
    ///
    /// - Parameter pieces: The pieces in order.
    private mutating func writePieces(_ pieces: [ChatMatchPiece]) {
        for piece in pieces {
            switch piece {
            case .variable(let number): write("piece", "variable", String(number))
            case .strings(let strings):
                flush()
                rows.append(["piece", "string"] + strings.map { String(gameBytes: $0) })
            }
        }
    }

    /// Writes lines in list order, each with its time's bits and its text.
    ///
    /// - Parameter lines: The lines.
    private mutating func writeLines(_ lines: [ChatLine]) {
        for line in lines {
            write("line", line.time.bitPattern.eightHexadecimalDigits, String(gameBytes: line.text))
        }
    }

    /// Returns the index of the state a handle field names, as `State` in `bots_chat.c` finds it, or `nil` outside
    /// 1 to 64.
    ///
    /// - Parameter field: The handle as the step gives it.
    /// - Returns: The index, whether or not a state is there.
    static func stateIndex(_ field: String) -> Int? {
        let number = integer(field)
        return number > 0 && number <= Int32(BotChatSystem.stateCount) ? Int(number) : nil
    }

    /// Returns the chat-state handle a field gives, as `atoi` reads it.
    ///
    /// - Parameter field: The field.
    /// - Returns: The handle.
    static func handle(_ field: String) -> ChatStateHandle { ChatStateHandle(rawValue: integer(field)) }

    /// Returns a field as C's `atoi` reads it.
    ///
    /// - Parameter field: The field.
    /// - Returns: The number.
    static func integer(_ field: String) -> Int32 { IntelligenceReplay.integer(field) }

    /// Returns a field of contexts as `strtoul` reads it, as the word the library takes.
    ///
    /// ```swift
    /// ChatReplay.context("4294967295")  // -1
    /// ```
    ///
    /// - Parameter field: The field, a number from 0 to 4,294,967,295.
    /// - Returns: The contexts' bits.
    static func context(_ field: String) -> Int32 { Int32(bitPattern: UInt32(field) ?? 0) }

    /// Returns a variable field: `nil` for `-` (a null pointer), else the text.
    ///
    /// - Parameter field: The field.
    /// - Returns: The variable.
    static func variable(_ field: String) -> String? { field == "-" ? nil : field }

    /// Returns what a 1024-byte buffer of `#` ended with a zero holds, up to its first zero, after the library
    /// wrote `bytes` from its start.
    ///
    /// ```swift
    /// ChatReplay.buffer(overlaidWith: Array("ab".utf8) + [0])  // "ab"
    /// ```
    ///
    /// - Parameter bytes: The bytes the library wrote, none when it left the buffer alone.
    /// - Returns: The buffer's text.
    static func buffer(overlaidWith bytes: [UInt8]) -> String {
        var buffer = [UInt8](repeating: UInt8(ascii: "#"), count: 1023) + [0]
        buffer.replaceSubrange(0..<min(bytes.count, 1023), with: bytes.prefix(1023))
        return String(gameBytes: ChatText.string(buffer))
    }
}
