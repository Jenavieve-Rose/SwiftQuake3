// SPDX-License-Identifier: GPL-2.0-or-later

/// What a ``NetworkChannel`` made of a packet.
///
/// ```swift
/// if case .message(let body) = channel.receive(packet).outcome { parse(MessageReader(body)) }
/// ```
public struct ChannelArrival: Equatable, Sendable {
    /// What the packet led to.
    public enum Outcome: Equatable, Sendable {
        /// A whole message, without its header.
        case message([UInt8])

        /// A part of a message that has more to come.
        case incomplete

        /// Nothing: the packet is thrown away.
        case refused(Refusal)
    }

    /// Why a packet was thrown away.
    public enum Refusal: Equatable, Sendable {
        /// It was too short for its header.
        case malformed

        /// Its checksum was wrong, so it isn't from the other end.
        case wrongChecksum

        /// It was older than the last message, which had the number given, or the same.
        case outOfOrder(last: Int32)

        /// It carried another part of the message than the next.
        case missingFragment

        /// It said that its part was longer than it is, or than a message can be.
        case illegalFragmentLength
    }

    /// The packet's header, or `nil` when it was too short or its checksum was wrong.
    public let header: ChannelHeader?

    /// How many messages before this one never came.
    ///
    /// It is 0 for a packet that was out of order.
    public let droppedCount: Int32

    /// What the packet led to.
    public let outcome: Outcome
}
