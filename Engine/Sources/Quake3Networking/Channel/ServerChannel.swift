// SPDX-License-Identifier: GPL-2.0-or-later

/// The server's end of a connection, with the protection of its protocol (`sv_net_chan.c`).
///
/// It wraps a ``NetworkChannel`` and ends each message. In protocol 68 it also scrambles what it sends and
/// unscrambles what arrives, for which it needs the commands of both ends. A message that comes while a long one is
/// still going out waits for its turn.
///
/// A message starts with one number, that of the last command that arrived.
///
/// ```swift
/// var channel = ServerChannel(version: .version68, port: client.port, challenge: challenge)
/// for packet in try channel.transmit(snapshot) { transport.send(packet.bytes, to: client.address) }
/// ```
public struct ServerChannel: Sendable {
    /// The number of bytes at the start of a message that aren't scrambled (`SV_ENCODE_START`).
    private static let plainSize = 4

    /// The same for a message from the client (`SV_DECODE_START`).
    private static let plainClientSize = 12

    /// The channel itself.
    public internal(set) var channel: NetworkChannel

    /// The version of the protocol.
    public let version: NetworkProtocol

    /// The number that this server gave to the connection.
    public let challenge: Int32

    /// The commands this end sent.
    public var sentCommands = ReliableCommands()

    /// The last command that arrived from the client (`lastClientCommandString`).
    public var lastReceivedCommand = ""

    /// The messages that wait, ended but not scrambled: the key depends on when they go.
    private var waiting: [[UInt8]] = []

    /// Creates the server's end of a new connection.
    ///
    /// - Parameters:
    ///   - version: The version of the protocol.
    ///   - port: The client's port identifier.
    ///   - challenge: The number that this server gave to the connection.
    public init(version: NetworkProtocol, port: UInt16, challenge: Int32) {
        self.version = version
        self.challenge = challenge
        channel = NetworkChannel(end: .server, port: port, checksumKey: version == .version71 ? challenge : nil)
    }

    /// Ends a message and returns the packets to send now (`SV_Netchan_Transmit`).
    ///
    /// ```swift
    /// let packets = try channel.transmit(snapshot)
    /// ```
    ///
    /// - Parameter message: The message, without its end.
    /// - Returns: The message's first packet. While an earlier message is still going out, its next packet instead,
    ///   and after its last the first of the message that waited longest.
    /// - Throws: ``MessageError`` when something went wrong while the message was written, or it is too long.
    public mutating func transmit(_ message: MessageWriter) throws(MessageError) -> [ChannelPacket] {
        var message = message
        message.write(ServerMessageKind.end.rawValue)
        let bytes = try message.finished()
        // Found out later, it would take the last part of the message before with it.
        guard bytes.count <= MessageWriter.maximumSize else { throw .tooLong(bytes.count) }
        guard channel.hasUnsentFragments else { return [try transmitNow(bytes)] }
        waiting.append(bytes)
        return try transmitNextFragment()
    }

    /// Returns the packets that come after the last (`SV_Netchan_TransmitNextFragment`).
    ///
    /// - Returns: The next part of the message that is going out, if there is one. After its last, also the first
    ///   packet of the message that waited longest.
    /// - Throws: ``MessageError`` when a message that waited is too long.
    public mutating func transmitNextFragment() throws(MessageError) -> [ChannelPacket] {
        guard let packet = channel.transmitNextFragment() else { return [] }
        guard !channel.hasUnsentFragments, !waiting.isEmpty else { return [packet] }
        return [packet, try transmitNow(waiting.removeFirst())]
    }

    /// Takes a packet from the client (`SV_Netchan_Process`).
    ///
    /// ```swift
    /// guard case .message(let body) = channel.receive(packet).outcome else { return }
    /// ```
    ///
    /// - Parameter packet: The packet.
    /// - Returns: What it led to. A message is readable.
    public mutating func receive(_ packet: [UInt8]) -> ChannelArrival {
        let arrival = channel.receive(packet)
        guard version == .version68, case .message(var body) = arrival.outcome,
            let numbers = PacketScramble.firstNumbers(3, of: body)
        else { return arrival }
        PacketScramble.apply(
            to: &body, from: Self.plainClientSize, key: challenge ^ numbers[0] ^ numbers[1],
            command: sentCommands[numbers[2]])
        return ChannelArrival(header: arrival.header, droppedCount: arrival.droppedCount, outcome: .message(body))
    }

    /// Scrambles an ended message and returns its first packet.
    ///
    /// - Parameter bytes: The message.
    /// - Returns: The packet.
    /// - Throws: ``MessageError/tooLong(_:)`` when the message is too long.
    private mutating func transmitNow(_ bytes: [UInt8]) throws(MessageError) -> ChannelPacket {
        var bytes = bytes
        if version == .version68 {
            PacketScramble.apply(
                to: &bytes, from: Self.plainSize, key: challenge ^ channel.outgoingSequence,
                command: lastReceivedCommand)
        }
        return try channel.transmit(bytes)
    }
}
