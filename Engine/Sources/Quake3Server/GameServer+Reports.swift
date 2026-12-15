// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The operator's commands that print what the server holds (`sv_ccmds.c`, `sv_world.c`).
extension GameServer {
    /// Prints the map and a line for each client: slot, score, ping, name, time since its last packet, address,
    /// port and rate (`SV_Status_f`, `sv_ccmds.c`).
    ///
    /// A client still joining shows `CNCT` for its ping, and a zombie `ZMBI`. Names are padded to 16 bytes, but
    /// colour codes count, so coloured names misalign as they do in id's table.
    mutating func printStatus() {
        guard isRunningForCommand() else { return }
        var text = "map: \(variables.string("mapname"))\n"
        text += "num score ping name            lastmsg address               qport rate\n"
        text += "--- ----- ---- --------------- ------- --------------------- ----- -----\n"
        let scores = scores()
        for client in bridge.clients.indices where bridge.clients[client].connection != .free {
            let entry = bridge.clients[client]
            text += Self.rightAligned(Int32(client), width: 3) + " "
            text += Self.rightAligned(scores[client] ?? 0, width: 5) + " "
            switch entry.connection {
            case .connected: text += "CNCT "
            case .zombie: text += "ZMBI "
            default: text += Self.rightAligned(min(entry.ping, 9999), width: 4) + " "
            }
            text += entry.name + "^7" + String(repeating: " ", count: max(16 - entry.name.gameBytes.count, 0))
            text += Self.rightAligned(time &- entry.lastPacketTime, width: 7) + " "
            let address = entry.address.description
            text += address + String(repeating: " ", count: max(22 - address.gameBytes.count, 0))
            text += Self.rightAligned(Int32(entry.channel.channel.port), width: 5)
            text += " " + Self.rightAligned(entry.rate, width: 5) + "\n"
        }
        bridge.print(text + "\n")
    }

    /// Prints the variables with a flag, as the server or system information would hold them
    /// (`SV_Serverinfo_f` and `SV_Systeminfo_f`, `sv_ccmds.c`).
    ///
    /// - Parameters:
    ///   - heading: The line before the pairs.
    ///   - flag: The flag of the variables.
    func printInformation(_ heading: String, of flag: ConsoleVariableFlags) {
        let information = variables.infoString(of: flag, size: .standard).text
        bridge.print(heading + Self.printedPairs(of: information))
    }

    /// Prints the user information of a client named by the first argument (`SV_DumpUser_f`, `sv_ccmds.c`).
    ///
    /// - Parameter arguments: The command and a name.
    func printUserInformation(_ arguments: CommandArguments) {
        guard isRunningForCommand() else { return }
        guard arguments.count == 2 else {
            bridge.print("Usage: info <userid>\n")
            return
        }
        guard let client = player(named: arguments[1]) else { return }
        bridge.print("userinfo\n--------\n" + Self.printedPairs(of: bridge.clients[client].userInfo))
    }

    /// Prints how many entities each of the 64 parts of the world holds (`SV_SectorList_f`, `sv_world.c`).
    ///
    /// id's world has room for 64 parts and uses 31; the rest are listed with none.
    mutating func printSectors() {
        var counts: [Int] = []
        if let world = bridge.world.take() {
            counts = world.sectorCounts
            bridge.world = consume world
        }
        var text = ""
        for sector in 0..<Self.sectorLimit {
            text += "sector \(sector): \(sector < counts.count ? counts[sector] : 0) entities\n"
        }
        bridge.print(text)
    }

    /// Returns each client's score from its player state, where the game module has one.
    ///
    /// - Returns: The scores by client number.
    private mutating func scores() -> [Int: Int32] {
        var scores: [Int: Int32] = [:]
        guard let machine = game.take() else { return scores }
        for client in bridge.clients.indices where bridge.clients[client].connection != .free {
            if let player = try? machine.player(client, in: bridge.layout) {
                scores[client] = machine.playerState(at: player).persistent[0]
            }
        }
        self.game = consume machine
        return scores
    }

    /// Returns an info string as one line for each pair, the key padded to 20 bytes (`Info_Print`,
    /// `common.c`).
    ///
    /// A key with no value ends the text with `MISSING VALUE`.
    ///
    /// ```swift
    /// GameServer.printedPairs(of: "\\sv_hostname\\noname")  // "sv_hostname         noname\n"
    /// ```
    ///
    /// - Parameter information: The info string.
    /// - Returns: The lines.
    static func printedPairs(of information: String) -> String {
        var fields = information.gameBytes.split(separator: 0x5C, omittingEmptySubsequences: false)
        if information.gameBytes.first == 0x5C { fields.removeFirst() }
        if fields.last?.isEmpty == true { fields.removeLast() }
        var text = ""
        var index = 0
        while index < fields.count {
            let key = String(gameBytes: fields[index])
            text += key + String(repeating: " ", count: max(20 - fields[index].count, 0))
            guard index + 1 < fields.count else { return text + "MISSING VALUE\n" }
            text += String(gameBytes: fields[index + 1]) + "\n"
            index += 2
        }
        return text
    }

    /// Returns a number right-aligned in so many places, as `%3i`, `%5i` or `%7i` prints it.
    ///
    /// ```swift
    /// GameServer.rightAligned(42, width: 5)  // "   42"
    /// ```
    ///
    /// - Parameters:
    ///   - number: The number.
    ///   - width: The fewest characters.
    /// - Returns: The text.
    static func rightAligned(_ number: Int32, width: Int) -> String {
        let text = "\(number)"
        return String(repeating: " ", count: max(width - text.count, 0)) + text
    }

    /// The number of parts id's world has room for (`AREA_NODES`, `sv_world.c`).
    static let sectorLimit = 64
}
