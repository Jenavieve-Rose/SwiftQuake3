// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The lines that the console shows about packets (`showpackets` and `showdrop`, `net_chan.c`).
///
/// ```swift
/// let log = ChannelLog(showsPackets: true, showsDrops: false)
/// log.lines(for: packet, from: .client)  // "client send   14 : s=5 ack=0\n"
/// ```
public struct ChannelLog: Sendable {
    /// A Boolean value that indicates whether every packet is shown (`showpackets`).
    public let showsPackets: Bool

    /// A Boolean value that indicates whether only packets that were lost or refused are shown (`showdrop`).
    public let showsDrops: Bool

    /// Creates a log.
    ///
    /// - Parameters:
    ///   - showsPackets: `true` to show every packet.
    ///   - showsDrops: `true` to show packets that were lost or refused.
    public init(showsPackets: Bool, showsDrops: Bool) {
        self.showsPackets = showsPackets
        self.showsDrops = showsDrops
    }

    /// Returns the line about a packet that was sent.
    ///
    /// - Parameters:
    ///   - packet: The packet.
    ///   - end: The end that sent it.
    /// - Returns: The line with its line break, or an empty string.
    public func lines(for packet: ChannelPacket, from end: ConnectionEnd) -> String {
        guard showsPackets else { return "" }
        let start = "\(end) send \(padded(packet.bytes.count)) : s=\(packet.header.sequence)"
        guard let fragment = packet.header.fragment else { return "\(start) ack=\(packet.acknowledged)\n" }
        return "\(start) fragment=\(fragment.start),\(fragment.count)\n"
    }

    /// Returns the lines about a packet that arrived.
    ///
    /// - Parameters:
    ///   - arrival: What the channel made of the packet.
    ///   - size: The packet's size in bytes.
    ///   - end: The end that got it.
    ///   - address: Where it came from.
    /// - Returns: The lines with their line breaks, or an empty string.
    public func lines(for arrival: ChannelArrival, size: Int, at end: ConnectionEnd, from address: NetworkAddress)
        -> String
    {
        guard let header = arrival.header else { return "" }
        var text = ""
        if showsPackets {
            let fragment = header.fragment.map { " fragment=\($0.start),\($0.count)" } ?? ""
            text += "\(end) recv \(padded(size)) : s=\(header.sequence)\(fragment)\n"
        }
        guard showsPackets || showsDrops else { return text }
        if arrival.droppedCount > 0 {
            text += "\(address):Dropped \(arrival.droppedCount) packets at \(header.sequence)\n"
        }
        guard case .refused(let reason) = arrival.outcome else { return text }
        switch reason {
        case .outOfOrder(let last): text += "\(address):Out of order packet \(header.sequence) at \(last)\n"
        case .missingFragment: text += "\(address):Dropped a message fragment\n"
        case .illegalFragmentLength: text += "\(address):illegal fragment length\n"
        case .malformed, .wrongChecksum: break
        }
        return text
    }

    /// Returns a number with spaces before it, at least four characters long.
    ///
    /// - Parameter number: The number.
    /// - Returns: The text.
    private func padded(_ number: Int) -> String {
        let digits = String(number)
        return String(repeating: " ", count: max(0, 4 - digits.count)) + digits
    }
}
