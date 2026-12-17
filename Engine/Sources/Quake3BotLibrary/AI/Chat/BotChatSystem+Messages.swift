// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_chat.c (`BotRemoveTildes` on `chatmessage`, `BotGetChatMessage`)

import Quake3Foundation

extension BotChatSystem {
    /// Removes the tildes from a state's line, in its buffer (`BotRemoveTildes`).
    ///
    /// - Parameter index: The state's index.
    mutating func removeTildes(ofState index: Int) {
        guard var state = states[index] else { return }
        ChatText.removeTildes(&state.message)
        state.message = Array(state.message.prefix(ChatLineReader.capacity))
        states[index] = state
    }

    /// Returns a state's line up to its zero byte, or nothing for a free state.
    ///
    /// - Parameter index: The state's index.
    /// - Returns: The line as game text.
    func messageText(ofState index: Int) -> String { ChatText.text(states[index]?.message ?? []) }

    /// Returns the bytes `BotGetChatMessage` writes for a state's line into a buffer of `capacity` bytes, and empties
    /// the line.
    ///
    /// The line loses its tildes first. Up to `capacity - 1` of its bytes are given, then zeros up to the buffer's
    /// end, as `strncpy` pads, the last byte always zero. Emptying writes a zero at the line's start and leaves the
    /// rest of the buffer.
    ///
    /// - Parameters:
    ///   - index: The state's index.
    ///   - capacity: The buffer's size in bytes, at least 1.
    /// - Returns: The buffer's bytes.
    mutating func takeMessage(ofState index: Int, capacity: Int) -> [UInt8] {
        removeTildes(ofState: index)
        guard capacity >= 1, var state = states[index] else { return [] }
        let copied = ChatText.string(state.message).prefix(capacity - 1)
        state.message[0] = 0
        states[index] = state
        return Array(copied) + [UInt8](repeating: 0, count: capacity - copied.count)
    }
}
