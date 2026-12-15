// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The size of id's buffer for a player's name, terminating zero included (`MAX_NETNAME`, `g_local.h`).
    static let nameCapacity = 36

    /// The size of id's buffer for a model's path, terminating zero included (`MAX_QPATH`, `q_shared.h`).
    static let pathCapacity = 64

    /// Returns a value of an info string, or empty text when the key is absent (`Info_ValueForKey`, `q_shared.c`).
    ///
    /// - Parameters:
    ///   - key: The key, matched without regard to case.
    ///   - info: The info string.
    /// - Returns: The value.
    static func value(of key: String, in info: String) -> String {
        (try? InfoString(info, size: .big))?.value(forKey: key) ?? ""
    }

    /// Returns a name without leading spaces, black colours or more than three spaces in a row
    /// (`ClientCleanName`, `g_client.c`).
    ///
    /// A colour escape takes its two bytes, and a caret at the very end ends the name. A name with nothing but
    /// colours, or nothing at all, becomes `UnnamedPlayer`.
    ///
    /// ```swift
    /// NativeGame.cleanName("  ^0Bad   ^1Name")  // "Bad   ^1Name"
    /// ```
    ///
    /// - Parameters:
    ///   - name: The name the player asked for.
    ///   - capacity: The size of id's buffer, terminating zero included.
    /// - Returns: The name, at most `capacity - 1` bytes.
    static func cleanName(_ name: String, capacity: Int = nameCapacity) -> String {
        let limit = capacity - 1
        let input = Array(name.gameBytes) + [0]
        var output: [UInt8] = []
        var colourlessCount = 0
        var spaces = 0
        var place = 0
        while input[place] != 0 {
            let byte = input[place]
            place += 1
            if output.isEmpty && byte == UInt8(ascii: " ") { continue }
            if byte == UInt8(ascii: "^") {
                if input[place] == 0 { break }
                // `ColorIndex`: the colour of black is 0.
                if (Int(input[place]) - 0x30) & 7 == 0 {
                    place += 1
                    continue
                }
                if output.count > limit - 2 { break }
                output += [byte, input[place]]
                place += 1
                continue
            }
            if byte == UInt8(ascii: " ") {
                spaces += 1
                if spaces > 3 { continue }
            } else {
                spaces = 0
            }
            if output.count > limit - 1 { break }
            output.append(byte)
            colourlessCount += 1
        }
        if output.isEmpty || colourlessCount == 0 { return "UnnamedPlayer" }
        return String(gameBytes: output)
    }

    /// Returns how many connected players are on a team (`TeamCount`, `g_client.c`).
    ///
    /// - Parameters:
    ///   - team: The team.
    ///   - ignored: A client not to count, or `nil`.
    /// - Returns: The count.
    func playerCount(on team: Team, ignoring ignored: Int?) -> Int {
        (0..<level.maximumClients).count {
            $0 != ignored && clients[$0].persistent.connection != .disconnected
                && clients[$0].session.team == team.rawValue
        }
    }

    /// Returns the team a new player joins: the smaller, or on a tie the one losing (`PickTeam`, `g_client.c`).
    ///
    /// - Parameter ignored: A client not to count, or `nil`.
    /// - Returns: The team.
    func pickTeam(ignoring ignored: Int?) -> Team {
        let blue = playerCount(on: .blue, ignoring: ignored)
        let red = playerCount(on: .red, ignoring: ignored)
        if blue > red { return .red }
        if red > blue { return .blue }
        return level.teamScores[Int(Team.blue.rawValue)] > level.teamScores[Int(Team.red.rawValue)] ? .red : .blue
    }

    /// Reads a client's session from its `session` variable (`G_ReadSessionData`, `g_session.c`).
    ///
    /// - Parameter client: The client's number.
    mutating func readSession(of client: Int) {
        let text = services.variableText(QVMFormat.format("session%i", .integer(Int32(client))))
        let numbers = QVMLibrary.integers(from: String(gameBytes: Array(text.gameBytes.prefix(1023))), count: 7)
        clients[client].session.team = numbers[0]
        clients[client].session.spectatorTime = numbers[1]
        clients[client].session.spectatorState = numbers[2]
        clients[client].session.spectatorClient = numbers[3]
        clients[client].session.wins = numbers[4]
        clients[client].session.losses = numbers[5]
        clients[client].session.teamLeader = numbers[6]
    }

    /// Starts a client's session on its first connection, and writes it (`G_InitSessionData`, `g_session.c`).
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - userInformation: The client's user info, whose `team` key starting with `s` makes it a spectator.
    /// In a team game it joins the smaller team under `g_teamAutoJoin`, and otherwise watches.
    ///
    /// - Throws: `EngineError` when the server stops the module or the variable
    ///   can't be set.
    mutating func initialiseSession(of client: Int, userInformation: String) throws(EngineError) {
        let gameType = variable(.gameType).integer
        var team = Team.free
        if gameType >= GameType.team.rawValue {
            if variable(.teamAutoJoin).integer != 0 {
                team = pickTeam(ignoring: nil)
                clients[client].session.team = team.rawValue
                try broadcastTeamChange(of: client, from: -1)
            } else {
                team = .spectator
            }
        } else if Self.value(of: "team", in: userInformation).gameBytes.first == UInt8(ascii: "s") {
            team = .spectator
        } else if gameType == GameType.tournament.rawValue {
            if level.nonSpectatorClientCount >= 2 { team = .spectator }
        } else {
            let limit = variable(.maximumGameClients).integer
            if limit > 0 && level.nonSpectatorClientCount >= Int(limit) { team = .spectator }
        }
        clients[client].session.team = team.rawValue
        clients[client].session.spectatorState = SpectatorState.free.rawValue
        clients[client].session.spectatorTime = level.time
        try writeSession(of: client)
    }
}
