// SPDX-License-Identifier: GPL-2.0-or-later

/// How a message's numbers are laid out (`oob` of `msg_t`, `qcommon.h`).
///
/// ```swift
/// var header = MessageReader(packet, mode: .bytes)
/// let sequence: Int32 = try header.read()
/// ```
public enum MessageMode: Sendable {
    /// Numbers of any width. Whole bytes are Huffman codes and the bits left over are plain.
    case bits

    /// Plain numbers of one, two or four bytes, the lowest byte first: packet headers and packets outside a channel.
    case bytes
}

/// How much text a message's reader and writer take at once.
///
/// ```swift
/// message.write("cs 0 \"\\mapname\\q3dm1\"", limit: .big)
/// ```
public enum MessageTextLimit: Int, Sendable {
    /// 1,023 bytes and the terminating zero: commands and most other text (`MAX_STRING_CHARS`, `q_shared.h`).
    case standard = 1024

    /// 8,191 bytes and the terminating zero: configuration strings (`BIG_INFO_STRING`, `q_shared.h`).
    case big = 8192
}

/// A reason why a message can't be sent.
///
/// A ``MessageWriter`` keeps the first one and throws it when the message is finished.
///
/// ```swift
/// do { packet = try message.finished() } catch .overflow { dropClient() }
/// ```
public enum MessageError: Error, Equatable, Sendable, CustomStringConvertible {
    /// More was written than the message has room for.
    case overflow(capacity: Int)

    /// A message of more bytes than a channel takes.
    case tooLong(Int)

    /// A number of a width that messages don't have, or that ``MessageMode/bytes`` doesn't.
    case unsupportedWidth(Int)

    /// An entity with a number outside 0 to 1023.
    case badEntityNumber(Int32)

    /// The reason on one line, as the console shows it.
    public var description: String {
        switch self {
        case .overflow(let capacity): "message overflowed its \(capacity) bytes"
        case .tooLong(let count): "Netchan_Transmit: length = \(count)"
        case .unsupportedWidth(let width): "bad bits \(width)"
        case .badEntityNumber(let number): "Bad entity number: \(number)"
        }
    }
}
