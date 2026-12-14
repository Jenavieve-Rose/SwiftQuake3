// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What comes before the message in a packet of a connection (`net_chan.c`).
///
/// ```swift
/// channel.receive(packet).header?.sequence  // 12
/// ```
public struct ChannelHeader: Equatable, Sendable {
    /// The part of a message that a packet carries.
    public struct Fragment: Equatable, Sendable {
        /// The distance in bytes from the start of the message.
        public let start: Int

        /// The number of bytes.
        ///
        /// A full part is always followed by another, which can be empty.
        public let count: Int
    }

    /// The bit of the sequence number that says that the packet carries a part (`FRAGMENT_BIT`).
    private static let fragmentBit: Int32 = .min

    /// The number of the message, which goes up by one for each.
    public let sequence: Int32

    /// The part, or `nil` when the packet carries the whole message.
    public let fragment: Fragment?

    /// Returns the bytes of a packet that starts with this header.
    ///
    /// - Parameters:
    ///   - body: The message or its part.
    ///   - port: The port identifier that a client sends, or `nil`.
    ///   - checksumKey: The connection's challenge, for a packet with a checksum, or `nil`.
    /// - Returns: The packet.
    func packet(body: some Collection<UInt8>, port: UInt16?, checksumKey: Int32?) -> [UInt8] {
        var writer = ByteWriter()
        writer.write(fragment == nil ? sequence : sequence | Self.fragmentBit)
        if let port { writer.write(port) }
        if let checksumKey { writer.write(checksum(key: checksumKey)) }
        if let fragment {
            writer.write(Int16(truncatingIfNeeded: fragment.start))
            writer.write(Int16(truncatingIfNeeded: fragment.count))
        }
        writer.write(bytes: body)
        return writer.bytes
    }

    /// Reads a header.
    ///
    /// - Parameters:
    ///   - reader: A reader at the start of a packet. It is left at the message.
    ///   - hasPort: `true` for a packet from a client.
    ///   - checksumKey: The connection's challenge, for a packet with a checksum, or `nil`.
    /// - Returns: The header, or `nil` when the checksum is wrong.
    /// - Throws: ``MalformedDataError`` when the packet is too short.
    static func read(
        from reader: inout BinaryReader, hasPort: Bool, checksumKey: Int32?
    ) throws(MalformedDataError) -> ChannelHeader? {
        let word = try reader.read(Int32.self)
        // The port has a use only to the code that finds the connection, through ``NetworkChannel/port(of:)``.
        if hasPort { try reader.skip(2) }
        let checksum = checksumKey == nil ? nil : try reader.read(Int32.self)
        var fragment: Fragment?
        if word & fragmentBit != 0 {
            let start = Int(try reader.read(Int16.self))
            fragment = Fragment(start: start, count: Int(try reader.read(Int16.self)))
        }
        let header = ChannelHeader(sequence: word & ~fragmentBit, fragment: fragment)
        if let checksumKey, checksum != header.checksum(key: checksumKey) { return nil }
        return header
    }

    /// Returns the checksum of a packet of protocol 71, which someone who can't see the traffic can't guess.
    ///
    /// It comes after the port and covers only the number of the message. The arithmetic wraps on both sides.
    ///
    /// - Parameter key: The connection's challenge.
    /// - Returns: The checksum.
    private func checksum(key: Int32) -> Int32 { key ^ (sequence &* key) }
}
