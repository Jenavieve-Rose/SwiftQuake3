// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Game
public import Quake3Networking

/// A command the game module or the server gave the console (`Cbuf_ExecuteText` and `Cbuf_AddText`, `cmd.c`).
///
/// The server keeps them until the engine takes them with ``GameServer/takeConsoleCommands()`` and runs them on
/// its console: the game asks for the next map this way, and a delayed `map_restart` comes back as one.
///
/// ```swift
/// for command in server.takeConsoleCommands() {
///     console.add(command.text, at: command.timing)
/// }
/// ```
public struct ConsoleCommand: Equatable, Sendable {
    /// When the command runs (`cbufExec_t`, `q_shared.h`).
    public typealias Timing = ConsoleTiming

    /// When the command runs.
    public var timing: Timing

    /// The command's text, which may hold several commands, each ending in a line feed or a semicolon.
    public var text: String
}

/// A packet the server sends, and where to (`NET_SendPacket`, `net_chan.c`).
///
/// The server keeps them until the engine takes them with ``GameServer/takeOutgoingPackets()`` and hands them to
/// the network or the loopback.
///
/// ```swift
/// for packet in server.takeOutgoingPackets() where packet.address == .loopback {
///     loopback.send(packet.bytes, from: .server)
/// }
/// ```
public struct ServerPacket: Equatable, Sendable {
    /// Where the packet goes.
    public let address: NetworkAddress

    /// The packet as it goes on the wire.
    public let bytes: [UInt8]
}
