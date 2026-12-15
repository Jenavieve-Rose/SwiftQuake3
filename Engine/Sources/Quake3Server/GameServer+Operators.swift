// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Networking

/// The operator's commands about clients and the server's settings (`sv_ccmds.c`).
extension GameServer {
    /// Drops a client named by the first argument, or every client but the host's (`all`), or every bot
    /// (`allbots`) (`SV_Kick_f`, `sv_ccmds.c`).
    ///
    /// - Parameter arguments: The command and a name.
    /// - Throws: `EngineError` when the game module fails.
    mutating func kick(_ arguments: CommandArguments) throws(EngineError) {
        guard isRunningForCommand() else { return }
        guard arguments.count == 2 else {
            bridge.print("Usage: kick <player name>\nkick all = kick everyone\nkick allbots = kick all bots\n")
            return
        }
        if let client = player(named: arguments[1]) {
            try kick(client)
            return
        }
        let target = arguments[1].lowercasedASCII
        guard target == "all" || target == "allbots" else { return }
        for client in bridge.clients.indices where bridge.clients[client].connection != .free {
            let address = bridge.clients[client].address
            if target == "all" ? address == .loopback : address != .bot { continue }
            try drop(client)
        }
    }

    /// Drops the client in the slot the first argument names (`SV_KickNum_f`, `sv_ccmds.c`).
    ///
    /// - Parameter arguments: The command and a slot number.
    /// - Throws: `EngineError` when the game module fails.
    mutating func kickByNumber(_ arguments: CommandArguments) throws(EngineError) {
        guard isRunningForCommand() else { return }
        guard arguments.count == 2 else {
            bridge.print("Usage: kicknum <client number>\n")
            return
        }
        if let client = player(numbered: arguments[1]) { try kick(client) }
    }

    /// Asks the authorize server to ban a client's address (`SV_Ban_f` and `SV_BanNum_f`, `sv_ccmds.c`).
    ///
    /// id's authorize server is gone and its name no longer resolves, so after the checks the command says so, as
    /// 1.32b does today.
    ///
    /// - Parameters:
    ///   - arguments: The command and a name or slot number.
    ///   - isByNumber: Whether the argument is a slot number (`banClient`) rather than a name (`banUser`).
    /// - Throws: `EngineError` when the game module fails.
    mutating func ban(_ arguments: CommandArguments, byNumber isByNumber: Bool) throws(EngineError) {
        guard isRunningForCommand() else { return }
        guard arguments.count == 2 else {
            bridge.print(isByNumber ? "Usage: banClient <client number>\n" : "Usage: banUser <player name>\n")
            return
        }
        guard let client = isByNumber ? player(numbered: arguments[1]) : player(named: arguments[1]) else { return }
        guard bridge.clients[client].address != .loopback else {
            try sendServerCommand("print \"Cannot kick host player\n\"", to: nil)
            return
        }
        bridge.print("Resolving authorize.quake3arena.com\n")
        bridge.print("Couldn't resolve address\n")
    }

    /// Sends a chat line from the console to every client (`SV_ConSay_f`, `sv_ccmds.c`).
    ///
    /// - Parameter arguments: The command and the words.
    /// - Throws: `EngineError` when the game module fails.
    mutating func say(_ arguments: CommandArguments) throws(EngineError) {
        guard isRunningForCommand(), arguments.count >= 2 else { return }
        var words = arguments.joined(from: 1)
        if words.hasPrefix("\"") { words = String(words.dropFirst().dropLast()) }
        try sendServerCommand("chat \"console: \(words)\n\"", to: nil)
    }

    /// Drops a client unless it is the host's, whom the clients are told can't be kicked.
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the game module fails.
    private mutating func kick(_ client: Int) throws(EngineError) {
        guard bridge.clients[client].address != .loopback else {
            try sendServerCommand("print \"Cannot kick host player\n\"", to: nil)
            return
        }
        try drop(client)
    }

    /// Drops a client as kicked, and counts its last packet as now so that its zombie lasts (`SV_Kick_f`).
    ///
    /// - Parameter client: The client's number.
    /// - Throws: `EngineError` when the game module fails.
    private mutating func drop(_ client: Int) throws(EngineError) {
        try dropClient(client, reason: "was kicked")
        bridge.clients[client].lastPacketTime = time
    }

    /// Returns `true` if the server runs; otherwise, `false`, after saying so.
    ///
    /// - Returns: Whether a command may go on.
    func isRunningForCommand() -> Bool {
        guard variables.integer("sv_running") == 0 else { return true }
        bridge.print("Server is not running.\n")
        return false
    }

    /// Returns the slot of the client with a name, compared in any case with and without its colour codes, or
    /// `nil` after saying there is none (`SV_GetPlayerByName`, `sv_ccmds.c`).
    ///
    /// - Parameter name: The name.
    /// - Returns: The client's number.
    func player(named name: String) -> Int? {
        guard variables.integer("sv_running") != 0 else { return nil }
        let wanted = name.lowercasedASCII
        for client in bridge.clients.indices where bridge.clients[client].connection != .free {
            let own = bridge.clients[client].name
            if own.lowercasedASCII == wanted || String(own.prefix(63)).withoutColourCodes.lowercasedASCII == wanted {
                return client
            }
        }
        bridge.print("Player \(name) is not on the server\n")
        return nil
    }

    /// Returns the slot a number names when a client is in it, or `nil` after saying why not
    /// (`SV_GetPlayerByNum`, `sv_ccmds.c`).
    ///
    /// - Parameter text: The slot's number, in decimal digits only.
    /// - Returns: The client's number.
    func player(numbered text: String) -> Int? {
        guard variables.integer("sv_running") != 0 else { return nil }
        guard text.gameBytes.allSatisfy({ (0x30...0x39).contains($0) }) else {
            bridge.print("Bad slot number: \(text)\n")
            return nil
        }
        let number = text.integerPrefix
        guard 0..<Int32(bridge.clients.count) ~= number else {
            bridge.print("Bad client slot: \(number)\n")
            return nil
        }
        guard bridge.clients[Int(number)].connection != .free else {
            bridge.print("Client \(number) is not active\n")
            return nil
        }
        return Int(number)
    }
}
