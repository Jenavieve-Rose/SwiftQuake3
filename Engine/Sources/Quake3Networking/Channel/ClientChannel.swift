// SPDX-License-Identifier: GPL-2.0-or-later

/// The client's end of a connection, with the protection of its protocol (`cl_net_chan.c`).
///
/// It wraps a ``NetworkChannel`` and ends each message. In protocol 68 it also scrambles what it sends and
/// unscrambles what arrives, for which it needs the commands of both ends.
///
/// A message starts with three numbers: the server's, that of the last message and that of the last command that
/// arrived.
///
/// ```swift
/// var channel = ClientChannel(version: .version68, port: 4242, challenge: challenge)
/// channel.receivedCommands[1] = "cs 5 \"1\""
/// ```
public struct ClientChannel: Sendable {
    /// The number of bytes at the start of a message that aren't scrambled (`CL_ENCODE_START`).
    private static let plainSize = 12

    /// The same for a message from the server (`CL_DECODE_START`).
    private static let plainServerSize = 4

    /// The channel itself.
    public internal(set) var channel: NetworkChannel

    /// The version of the protocol.
    public let version: NetworkProtocol

    /// The number that the server gave to this connection.
    public let challenge: Int32

    /// The commands this end sent.
    public var sentCommands = ReliableCommands()

    /// The commands that arrived from the server.
    public var receivedCommands = ReliableCommands()

    /// Creates the client's end of a new connection.
    ///
    /// - Parameters:
    ///   - version: The version of the protocol.
    ///   - port: The client's port identifier.
    ///   - challenge: The number that the server gave to this connection.
    public init(version: NetworkProtocol, port: UInt16, challenge: Int32) {
        self.version = version
        self.challenge = challenge
        channel = NetworkChannel(end: .client, port: port, checksumKey: version == .version71 ? challenge : nil)
    }

    /// Ends a message and returns its first packet (`CL_Netchan_Transmit`).
    ///
    /// ```swift
    /// let packet = try channel.transmit(message)
    /// ```
    ///
    /// - Parameter message: The message, without its end.
    /// - Returns: The packet. While the channel has unsent fragments, ``transmitNextFragment()`` gives the rest.
    /// - Throws: ``MessageError`` when something went wrong while the message was written.
    public mutating func transmit(_ message: MessageWriter) throws(MessageError) -> ChannelPacket {
        var message = message
        message.write(ClientMessageKind.end.rawValue)
        var bytes = try message.finished()
        if version == .version68, let numbers = PacketScramble.firstNumbers(3, of: bytes) {
            PacketScramble.apply(
                to: &bytes, from: Self.plainSize, key: challenge ^ numbers[0] ^ numbers[1],
                command: receivedCommands[numbers[2]])
        }
        return try channel.transmit(bytes)
    }

    /// Returns the packet of the next part of the last message (`CL_Netchan_TransmitNextFragment`).
    ///
    /// - Returns: The packet, or `nil` when all of the message has been sent.
    public mutating func transmitNextFragment() -> ChannelPacket? { channel.transmitNextFragment() }

    /// Takes a packet from the server (`CL_Netchan_Process`).
    ///
    /// ```swift
    /// guard case .message(let body) = channel.receive(packet).outcome else { return }
    /// ```
    ///
    /// - Parameter packet: The packet.
    /// - Returns: What it led to. A message is readable.
    public mutating func receive(_ packet: [UInt8]) -> ChannelArrival {
        let arrival = channel.receive(packet)
        guard version == .version68, let header = arrival.header, case .message(var body) = arrival.outcome,
            let numbers = PacketScramble.firstNumbers(1, of: body)
        else { return arrival }
        PacketScramble.apply(
            to: &body, from: Self.plainServerSize, key: challenge ^ header.sequence, command: sentCommands[numbers[0]])
        return ChannelArrival(header: header, droppedCount: arrival.droppedCount, outcome: .message(body))
    }
}
