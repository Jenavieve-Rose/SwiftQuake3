// SPDX-License-Identifier: GPL-2.0-or-later

/// A version of the protocol that a client and a server speak to each other.
///
/// The messages are the same in both. What differs is how the packets around them are protected, and the words of
/// the packets that set up a connection.
///
/// ```swift
/// NetworkProtocol(rawValue: 68)  // .version68
/// ```
public enum NetworkProtocol: Int32, CaseIterable, Sendable {
    /// The protocol of the 1.32b release (`PROTOCOL_VERSION`, `qcommon.h`), whose packets are scrambled with the
    /// text of commands.
    case version68 = 68

    /// The protocol of the servers that still run today (D-15), whose packets carry a checksum.
    case version71 = 71
}

/// One of the two machines of a connection (`netsrc_t`, `qcommon.h`).
///
/// ```swift
/// ConnectionEnd.server.description  // "server"
/// ```
public enum ConnectionEnd: String, Sendable, CustomStringConvertible {
    /// The player's machine, which names its port in each packet because some routers change it.
    case client

    /// The machine that runs the game.
    case server

    /// The word that the console shows for the end.
    public var description: String { rawValue }
}
