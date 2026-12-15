// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation
public import Quake3Networking

/// What the engine asks of the server about its clients: packets in and out, reliable commands, drops and
/// timeouts.
extension GameServer {
    /// Handles a packet that reached the server (`SV_PacketEvent`, `sv_main.c`).
    ///
    /// ```swift
    /// while let packet = loopback.receive(at: .server) { try server.receive(packet, from: .loopback) }
    /// ```
    ///
    /// - Parameters:
    ///   - packet: The packet as it came.
    ///   - address: Where it came from.
    /// - Throws: `EngineError` when the game module fails, or for an error that ends the level.
    public mutating func receive(_ packet: [UInt8], from address: NetworkAddress) throws(EngineError) {
        let bridge = bridge
        try withGame { machine throws(EngineError) in try bridge.receive(packet, from: address, in: &machine) }
    }

    /// Returns the packets the server sent since the last time, and forgets them.
    ///
    /// - Returns: The packets in the order they were sent.
    public func takeOutgoingPackets() -> [ServerPacket] { bridge.takeOutgoingPackets() }

    /// Returns the commands the game module and the server queued for the console since the last time, and
    /// forgets them.
    ///
    /// - Returns: The commands in the order they were queued.
    public func takeConsoleCommands() -> [ConsoleCommand] { bridge.takeConsoleCommands() }

    /// Sends a reliable command to one client, or to every client that has the game state
    /// (`SV_SendServerCommand`, `sv_main.c`).
    ///
    /// ```swift
    /// try server.sendServerCommand("print \"Server restarting.\n\"", to: nil)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The command.
    ///   - client: The client's number, or `nil` for every client.
    /// - Throws: `EngineError` when the game module fails while a client with too many commands is dropped.
    public mutating func sendServerCommand(_ text: String, to client: Int?) throws(EngineError) {
        let bridge = bridge
        try withGame { machine throws(EngineError) in
            if let client {
                guard bridge.isClient(client) else { return }
                try bridge.sendServerCommand(text, to: client, in: &machine)
            } else {
                try bridge.sendServerCommand(text, in: &machine)
            }
        }
    }

    /// Drops a client (`SV_DropClient`, `sv_client.c`).
    ///
    /// - Parameters:
    ///   - client: The client's number. A number outside the slots is passed over.
    ///   - reason: Why, which everyone is told.
    /// - Throws: `EngineError` when the game module fails.
    public mutating func dropClient(_ client: Int, reason: String) throws(EngineError) {
        let bridge = bridge
        guard bridge.isClient(client) else { return }
        try withGame { machine throws(EngineError) in try bridge.dropClient(client, reason: reason, in: &machine) }
    }

    /// Frees the slots of old zombies and drops clients silent for too long (`SV_CheckTimeouts`, `sv_main.c`).
    ///
    /// - Throws: `EngineError` when the game module fails.
    public mutating func checkTimeouts() throws(EngineError) {
        let bridge = bridge
        try withGame { machine throws(EngineError) in try bridge.checkTimeouts(in: &machine) }
    }

    /// Offers a console line the engine doesn't know to the game module (`SV_GameCommand`, `sv_game.c`).
    ///
    /// id's `Cmd_ExecuteString` calls this last, while a server runs; the module reads the line's words through
    /// `trap_Argv`.
    ///
    /// ```swift
    /// _ = try server.runGameCommand(CommandArguments(tokenizing: "addip 10.0.0.*"))
    /// ```
    ///
    /// - Parameter arguments: The command line.
    /// - Returns: `true` if the module ran it; otherwise, `false`, as it is when no level runs.
    /// - Throws: `EngineError` when the game module fails.
    public mutating func runGameCommand(_ arguments: CommandArguments) throws(EngineError) -> Bool {
        guard isRunning else { return false }
        bridge.arguments = arguments
        return try withGame { game throws(EngineError) in try game.consoleCommand() }
    }
}
