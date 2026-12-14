// SPDX-License-Identifier: GPL-2.0-or-later
import Synchronization

/// The way packets go between a client and a server in one process (`NET_SendLoopPacket`, `net_chan.c`).
///
/// Nothing is lost on it, unless one end doesn't listen for a while: then the oldest packets make room. The two ends
/// can be on different actors. A packet is there for the other as soon as ``send(_:from:)`` returns.
///
/// ```swift
/// let loopback = LoopbackTransport()
/// loopback.send(packet.bytes, from: .client)
/// let received = loopback.receive(at: .server)
/// ```
public final class LoopbackTransport: Sendable {
    /// How many packets wait for each end at most (`MAX_LOOPBACK`), enough for the largest game state.
    public static let capacity = 16

    /// The packets that wait for each end, the oldest first.
    private struct Queues {
        /// Those for the client.
        var client: [[UInt8]] = []

        /// Those for the server.
        var server: [[UInt8]] = []
    }

    /// The packets that wait.
    private let queues = Mutex(Queues())

    /// Creates a transport with nothing on it.
    public init() {}

    /// Sends a packet to the other end.
    ///
    /// - Parameters:
    ///   - packet: The packet.
    ///   - end: The end that sends it.
    public func send(_ packet: [UInt8], from end: ConnectionEnd) {
        queues.withLock { queues in
            switch end {
            case .client: queues.server = (queues.server + [packet]).suffix(Self.capacity)
            case .server: queues.client = (queues.client + [packet]).suffix(Self.capacity)
            }
        }
    }

    /// Takes the oldest packet that waits for an end (`NET_GetLoopPacket`).
    ///
    /// - Parameter end: The end that asks.
    /// - Returns: The packet, or `nil` when there is none.
    public func receive(at end: ConnectionEnd) -> [UInt8]? {
        queues.withLock { queues in
            switch end {
            case .client: queues.client.isEmpty ? nil : queues.client.removeFirst()
            case .server: queues.server.isEmpty ? nil : queues.server.removeFirst()
            }
        }
    }
}
