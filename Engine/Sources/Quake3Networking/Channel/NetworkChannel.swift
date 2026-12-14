// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A packet that is ready to send.
///
/// ```swift
/// transport.send(packet.bytes, to: server)
/// ```
public struct ChannelPacket: Equatable, Sendable {
    /// What its first bytes say.
    public let header: ChannelHeader

    /// The number of the last message that this end got when it sent the packet.
    public let acknowledged: Int32

    /// The packet.
    public let bytes: [UInt8]
}

/// One end's side of a connection: numbered messages, cut up when they are long (`netchan_t`, `net_chan.c`).
///
/// UDP can lose packets, repeat them and change their order. The channel delivers each message at most once and
/// never an older one after a newer one. It doesn't send anything again: commands that must arrive are repeated in
/// each message until the other side has them, which is the work of the messages themselves.
///
/// The channel only makes and takes packets. Sending them is the caller's work, and so is calling
/// ``transmitNextFragment()``, at the speed the connection allows, while ``hasUnsentFragments``.
///
/// ```swift
/// var channel = NetworkChannel(end: .client, port: 4242)
/// let packet = try channel.transmit(message)
/// ```
public struct NetworkChannel: Sendable {
    /// The largest packet in bytes (`MAX_PACKETLEN`).
    public static let maximumPacketSize = 1400

    /// The number of bytes of a message in a packet, when it doesn't fit in one (`FRAGMENT_SIZE`).
    public static let fragmentSize = maximumPacketSize - 100

    /// The end that this machine is.
    public let end: ConnectionEnd

    /// The number by which the server tells clients behind one router apart (`qport`).
    public let port: UInt16

    /// The connection's challenge when its packets carry a checksum, or `nil`.
    private let checksumKey: Int32?

    /// The number of the next message to send.
    ///
    /// After 2,147,483,647 messages the numbers run into the bit that marks a part, and the connection ends. At 125
    /// messages a second that takes half a year.
    public internal(set) var outgoingSequence: Int32 = 1

    /// The number of the last message that arrived.
    public internal(set) var incomingSequence: Int32 = 0

    /// How many messages before the last that arrived never came.
    public private(set) var droppedCount: Int32 = 0

    /// The message being sent in parts.
    private var outgoing: [UInt8] = []

    /// How much of ``outgoing`` has been sent, or `nil` when there is nothing more to send.
    private var sentCount: Int?

    /// The number of the message that ``incoming`` belongs to.
    private var fragmentSequence: Int32 = 0

    /// The parts that have arrived of a message.
    private var incoming: [UInt8] = []

    /// Creates a channel for a new connection (`Netchan_Setup`).
    ///
    /// - Parameters:
    ///   - end: The end that this machine is.
    ///   - port: The client's port identifier.
    ///   - checksumKey: The connection's challenge for protocol 71, or `nil` for protocol 68, whose packets are
    ///     scrambled by ``ClientChannel`` and ``ServerChannel``.
    public init(end: ConnectionEnd, port: UInt16, checksumKey: Int32? = nil) {
        self.end = end
        self.port = port
        self.checksumKey = checksumKey
    }

    /// A Boolean value that indicates whether parts of the last message are still to be sent.
    public var hasUnsentFragments: Bool { sentCount != nil }

    /// The number of bytes of the last message that are still to be sent.
    ///
    /// A server waits longer before the next part the more there are. It can be 0 while an empty last part is due.
    public var unsentByteCount: Int { sentCount.map { outgoing.count - $0 } ?? 0 }

    /// Returns the port identifier in a packet from a client, for finding its connection.
    ///
    /// ```swift
    /// let client = clients.first { $0.address == sender && $0.port == NetworkChannel.port(of: packet) }
    /// ```
    ///
    /// - Parameter packet: The packet.
    /// - Returns: The identifier, or `nil` when the packet is too short.
    public static func port(of packet: [UInt8]) -> UInt16? {
        guard packet.count >= 6 else { return nil }
        return UInt16(packet[4]) | UInt16(packet[5]) << 8
    }

    /// Returns the packet of a message, or of its first part (`Netchan_Transmit`).
    ///
    /// Parts of the last message that weren't sent yet are given up.
    ///
    /// ```swift
    /// transport.send(try channel.transmit(message).bytes, to: server)
    /// ```
    ///
    /// - Parameter message: The message. It can be empty.
    /// - Returns: The packet.
    /// - Throws: ``MessageError/tooLong(_:)`` when the message is longer than ``MessageWriter/maximumSize``.
    public mutating func transmit(_ message: [UInt8]) throws(MessageError) -> ChannelPacket {
        guard message.count <= MessageWriter.maximumSize else { throw .tooLong(message.count) }
        guard message.count < Self.fragmentSize else {
            outgoing = message
            return nextFragment(after: 0)
        }
        sentCount = nil
        defer { outgoingSequence &+= 1 }
        return packet(ChannelHeader(sequence: outgoingSequence, fragment: nil), body: message)
    }

    /// Returns the packet of the next part of the last message (`Netchan_TransmitNextFragment`).
    ///
    /// ```swift
    /// if let packet = channel.transmitNextFragment() { transport.send(packet.bytes, to: server) }
    /// ```
    ///
    /// - Returns: The packet, or `nil` when all of the message has been sent.
    public mutating func transmitNextFragment() -> ChannelPacket? {
        sentCount.map { nextFragment(after: $0) }
    }

    /// Takes a packet from the other end (`Netchan_Process`).
    ///
    /// ```swift
    /// let arrival = channel.receive(packet)
    /// ```
    ///
    /// - Parameter packet: The packet.
    /// - Returns: What it led to.
    public mutating func receive(_ packet: [UInt8]) -> ChannelArrival {
        var reader = BinaryReader(packet, file: "packet")
        let result: ChannelHeader?
        do {
            result = try ChannelHeader.read(from: &reader, hasPort: end == .server, checksumKey: checksumKey)
        } catch {
            return ChannelArrival(header: nil, droppedCount: 0, outcome: .refused(.malformed))
        }
        guard let header = result else {
            return ChannelArrival(header: nil, droppedCount: 0, outcome: .refused(.wrongChecksum))
        }
        guard header.sequence > incomingSequence else {
            return ChannelArrival(
                header: header, droppedCount: 0, outcome: .refused(.outOfOrder(last: incomingSequence)))
        }
        droppedCount = header.sequence - (incomingSequence + 1)
        let body = packet.suffix(reader.remaining)
        let outcome = header.fragment.map { receive($0, of: header.sequence, body: body) } ?? .message(Array(body))
        if case .message = outcome { incomingSequence = header.sequence }
        return ChannelArrival(header: header, droppedCount: droppedCount, outcome: outcome)
    }

    /// Returns the packet of a part of ``outgoing``.
    ///
    /// - Parameter start: How much of the message has been sent.
    /// - Returns: The packet.
    private mutating func nextFragment(after start: Int) -> ChannelPacket {
        let count = min(Self.fragmentSize, outgoing.count - start)
        let fragment = ChannelHeader.Fragment(start: start, count: count)
        let packet = packet(
            ChannelHeader(sequence: outgoingSequence, fragment: fragment), body: outgoing[start..<(start + count)])
        if count == Self.fragmentSize {
            // A message that ends here still needs an empty part, or the other side would wait for more.
            sentCount = start + count
        } else {
            sentCount = nil
            outgoingSequence &+= 1
        }
        return packet
    }

    /// Returns a packet with this end's fields in its header.
    ///
    /// - Parameters:
    ///   - header: The header.
    ///   - body: The message or its part.
    /// - Returns: The packet.
    private func packet(_ header: ChannelHeader, body: some Collection<UInt8>) -> ChannelPacket {
        ChannelPacket(
            header: header, acknowledged: incomingSequence,
            bytes: header.packet(body: body, port: end == .client ? port : nil, checksumKey: checksumKey))
    }

    /// Adds a part to ``incoming``.
    ///
    /// Only the next part is of use. Any other is lost, and with it the message, unless the next still comes.
    ///
    /// - Parameters:
    ///   - fragment: What the packet says about the part.
    ///   - sequence: The message's number.
    ///   - body: What follows the header.
    /// - Returns: The message when the part is its last.
    private mutating func receive(
        _ fragment: ChannelHeader.Fragment, of sequence: Int32, body: ArraySlice<UInt8>
    ) -> ChannelArrival.Outcome {
        if sequence != fragmentSequence {
            fragmentSequence = sequence
            incoming = []
        }
        guard fragment.start == incoming.count else { return .refused(.missingFragment) }
        guard 0...body.count ~= fragment.count, incoming.count + fragment.count <= MessageWriter.maximumSize else {
            return .refused(.illegalFragmentLength)
        }
        incoming += body.prefix(fragment.count)
        if fragment.count == Self.fragmentSize { return .incomplete }
        defer { incoming = [] }
        return .message(incoming)
    }
}
