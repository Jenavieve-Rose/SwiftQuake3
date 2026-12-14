// SPDX-License-Identifier: GPL-2.0-or-later
import Network
import Quake3Foundation

/// Where a packet comes from or goes to (`netadr_t`, `qcommon.h`).
///
/// Addresses are equal when their ports are too. ``hasSameHost(as:)`` leaves the port out.
///
/// ```swift
/// let server = NetworkAddress("192.168.1.20")  // port 27960
/// ```
public enum NetworkAddress: Hashable, Sendable {
    /// The other end in this process: a game against bots, or the player of the machine that runs the server.
    case loopback

    /// A player that the server's own machine plays, who gets no packets.
    case bot

    /// An IPv4 address, its four numbers in order, and a port.
    case ipv4(SIMD4<UInt8>, port: UInt16)

    /// Every machine on the local network, over IPv4.
    case ipv4Broadcast(port: UInt16)

    /// An IPv6 address, its 16 bytes in order, and a port. A link-local address is only good on one network
    /// interface, whose index is the scope; for others it is 0.
    case ipv6(SIMD16<UInt8>, scope: UInt32, port: UInt16)

    /// Every server on the local network that listens for IPv6 players.
    case ipv6Multicast(port: UInt16)

    /// The port a server uses when nothing else is said (`PORT_SERVER`, `qcommon.h`).
    public static let standardPort: UInt16 = 27960

    /// The group that servers join to be found over IPv6.
    ///
    /// It is not in 1.32b: other servers of today use it (D-13).
    public static let multicastGroup = "ff04::696f:7175:616b:6533"

    /// Returns `true` if two addresses are the same machine, whatever their ports; otherwise, `false`
    /// (`NET_CompareBaseAdr`, `net_chan.c`).
    ///
    /// ```swift
    /// guard sender.hasSameHost(as: server) else { return }
    /// ```
    ///
    /// - Parameter other: The other address.
    /// - Returns: `true` if the hosts match. A bot, a broadcast and a multicast match nothing.
    public func hasSameHost(as other: NetworkAddress) -> Bool {
        switch (self, other) {
        case (.loopback, .loopback): true
        case (.ipv4(let first, _), .ipv4(let second, _)): first == second
        case (.ipv6(let first, _, _), .ipv6(let second, _, _)): first == second
        default: false
        }
    }
}

/// Addresses as text: `a.b.c.d:port` and `[address]:port`.
extension NetworkAddress: LosslessStringConvertible {
    /// Creates an address from text with numbers (`NET_StringToAdr`, `net_chan.c`).
    ///
    /// Names other than `localhost` have to be looked up first. A port is read the way id reads it: anything that
    /// isn't a number is 0, and a number that is too large wraps. 255.255.255.255 is no address, as with id.
    ///
    /// ```swift
    /// NetworkAddress("[fe80::1%en0]:27961")
    /// ```
    ///
    /// - Parameter text: `localhost`, or an address of either kind. The port can be missing, and without one an IPv6
    ///   address needs no brackets.
    public init?(_ text: String) {
        if text == "localhost" {
            self = .loopback
            return
        }
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        // Only an IPv4 address has a dot before its first colon.
        guard let host = parts.first, host.contains(".") else {
            guard let address = Self.ipv6Address(text) else { return nil }
            self = address
            return
        }
        guard let address = IPv4Address(String(host)), address != .broadcast else { return nil }
        self = .ipv4(SIMD4(address.rawValue), port: parts.count > 1 ? Self.port(parts[1]) : Self.standardPort)
    }

    /// Returns the address in text with an IPv6 one.
    ///
    /// - Parameter text: The text, with or without brackets.
    /// - Returns: The address, or `nil` when there is none or its interface isn't on this machine.
    private static func ipv6Address(_ text: String) -> NetworkAddress? {
        let parts = text.split(separator: "]", maxSplits: 1, omittingEmptySubsequences: false)
        let host = parts[0].hasPrefix("[") ? parts[0].dropFirst() : parts[0]
        guard let address = IPv6Address(String(host)), !host.contains("%") || address.interface != nil else {
            return nil
        }
        let rest = parts.count > 1 ? parts[1] : ""
        return .ipv6(
            SIMD16(address.rawValue), scope: UInt32(address.interface?.index ?? 0),
            port: rest.hasPrefix(":") ? port(rest.dropFirst()) : standardPort)
    }

    /// Returns the port in text.
    ///
    /// - Parameter text: What follows the colon.
    /// - Returns: The port.
    private static func port(_ text: Substring) -> UInt16 {
        UInt16(truncatingIfNeeded: String(text).integerPrefix)
    }

    /// The address as the console shows it (`NET_AdrToString`, `net_chan.c`), or a word for one without numbers.
    public var description: String {
        switch self {
        case .loopback: "loopback"
        case .bot: "bot"
        case .ipv4, .ipv4Broadcast: "\(hostDescription):\(portDescription)"
        case .ipv6, .ipv6Multicast: "[\(hostDescription)]:\(portDescription)"
        }
    }

    /// The address without its port, and without brackets.
    public var hostDescription: String {
        switch self {
        case .loopback, .bot: description
        case .ipv4(let host, _): host.indices.map { "\(host[$0])" }.joined(separator: ".")
        case .ipv4Broadcast: "255.255.255.255"
        case .ipv6(let host, let scope, _): Self.text(of: host, scope: scope)
        case .ipv6Multicast: Self.multicastGroup
        }
    }

    /// The port's digits, or an empty string for an address without one.
    private var portDescription: String {
        switch self {
        case .loopback, .bot: ""
        case .ipv4(_, let port), .ipv4Broadcast(let port), .ipv6(_, _, let port), .ipv6Multicast(let port): "\(port)"
        }
    }

    /// Returns the shortest text of an IPv6 address.
    ///
    /// - Parameters:
    ///   - host: The address's bytes.
    ///   - scope: The index of its interface, or 0.
    /// - Returns: The text, with the interface's name after a percent sign when there is one.
    private static func text(of host: SIMD16<UInt8>, scope: UInt32) -> String {
        let groups = stride(from: 0, to: 16, by: 2).map { UInt16(host[$0]) << 8 | UInt16(host[$0 + 1]) }
        let digits = groups.map { String($0, radix: 16) }.joined(separator: ":")
        let plain = IPv6Address(digits).map { "\($0)" } ?? digits
        guard scope != 0 else { return plain }
        // An interface that has gone away keeps its number.
        return IPv6Address("\(plain)%\(scope)").flatMap { $0.interface == nil ? nil : "\($0)" } ?? "\(plain)%\(scope)"
    }
}
