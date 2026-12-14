// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Text in messages.
///
/// Text ends at its zero byte, at the end of the message, or after as many bytes as its limit allows, when the rest
/// stays for the next read. A percent sign becomes a dot, because id's code later uses such text as a format.
extension MessageReader {
    /// Reads text (`MSG_ReadString`, `MSG_ReadBigString`).
    ///
    /// ```swift
    /// let command = message.readText()
    /// ```
    ///
    /// - Parameter limit: How long the text can be. ``MessageTextLimit/standard`` also turns bytes above 127 into
    ///   dots.
    /// - Returns: The text, which is empty when the message has ended.
    public mutating func readText(limit: MessageTextLimit = .standard) -> String {
        let bytes = readTextBytes(limit: limit) { $0 == 0 }
        guard limit == .standard else { return String(gameBytes: bytes) }
        return String(gameBytes: bytes.map { $0 > 127 ? UInt8(ascii: ".") : $0 })
    }

    /// Reads text up to the end of its line (`MSG_ReadStringLine`).
    ///
    /// ```swift
    /// let command = packet.readLine()
    /// ```
    ///
    /// - Returns: The line without its line feed. It is empty when the message has ended.
    public mutating func readLine() -> String {
        String(gameBytes: readTextBytes(limit: .standard) { $0 == 0 || $0 == UInt8(ascii: "\n") })
    }

    /// Reads bytes up to one that ends the text, which is read too but not returned.
    ///
    /// - Parameters:
    ///   - limit: How long the text can be.
    ///   - isEnd: Returns `true` for a byte that ends the text.
    /// - Returns: The bytes, with dots for percent signs.
    private mutating func readTextBytes(limit: MessageTextLimit, isEnd: (UInt8) -> Bool) -> [UInt8] {
        var bytes: [UInt8] = []
        while bytes.count < limit.rawValue - 1 {
            // The end of the message also ends its text: packets outside a channel have no zero byte.
            guard let byte: UInt8 = try? read(), !isEnd(byte) else { break }
            bytes.append(byte == UInt8(ascii: "%") ? UInt8(ascii: ".") : byte)
        }
        return bytes
    }
}
