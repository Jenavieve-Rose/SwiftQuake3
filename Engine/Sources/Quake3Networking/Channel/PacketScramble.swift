// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The scramble of a message's body in protocol 68 (`cl_net_chan.c`, `sv_net_chan.c`).
///
/// Each byte is combined with a key that changes from byte to byte with the text of a command that both ends have.
/// The same steps scramble and unscramble. It has no cases because it is never instantiated.
enum PacketScramble {
    /// Scrambles the end of a message, or undoes it.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - start: The number of bytes at its start to leave alone, which is even.
    ///   - key: The number the key starts from, of which only the lowest byte counts.
    ///   - command: The command. It repeats when it is shorter than the message.
    static func apply(to message: inout [UInt8], from start: Int, key: Int32, command: String) {
        let text = command.gameBytes.prefix { $0 != 0 }.map(\.filteredForMessages)
        var key = UInt8(truncatingIfNeeded: key)
        for index in message.indices.dropFirst(start) {
            if !text.isEmpty { key ^= text[(index - start) % text.count] << UInt8(index & 1) }
            message[index] ^= key
        }
    }

    /// Returns the first numbers of a message, which are never scrambled.
    ///
    /// - Parameters:
    ///   - count: How many there are.
    ///   - message: The message.
    /// - Returns: The numbers, or `nil` when the message is too short to have them.
    static func firstNumbers(_ count: Int, of message: [UInt8]) -> [Int32]? {
        var reader = MessageReader(message)
        return try? (0..<count).map { _ in try reader.read() }
    }
}
