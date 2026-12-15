// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport

@testable import Quake3Server

/// The rows the capture harness writes about the server's clients (`WriteClients`, `Reference/id/server_clients.c`).
///
/// A retail trace keeps game text only as its length and CRC-32 (`Reference/server.py`, `summary_row`); a trace
/// that holds no retail data keeps the text. The rows remember which configstrings they have written, as the
/// harness does, so that a configstring appears again only when it changes.
///
/// ```swift
/// var rows = ClientRows(isSummary: true)
/// let written = rows.clients(of: bridge) { client in nil }
/// ```
struct ClientRows {
    /// A Boolean value that indicates whether game text becomes its length and CRC-32.
    let isSummary: Bool

    /// Each configstring as the rows last wrote it; the harness starts with none written.
    private var written = [String](repeating: "", count: ConfigurationStrings.count)

    /// Creates the rows of a trace.
    ///
    /// - Parameter isSummary: Whether game text becomes its length and CRC-32.
    init(isSummary: Bool) { self.isSummary = isSummary }

    /// Returns a row that ends with game text.
    ///
    /// - Parameters:
    ///   - label: The row's first field.
    ///   - keys: The numbers between the label and the text.
    ///   - text: The text.
    /// - Returns: The row.
    func text(_ label: String, _ keys: [String], _ text: String) -> [String] {
        [label] + keys + (isSummary ? SpawnReplay.textFields(text) : [text])
    }

    /// Returns the rows of printed text: in a summary one for each line, without the empty end after a last line
    /// feed, as `summary_row` splits them; otherwise one `print` row with all of it.
    ///
    /// - Parameter output: The text.
    /// - Returns: The rows.
    func lines(of output: String) -> [[String]] {
        guard !output.isEmpty else { return [] }
        guard isSummary else { return [["print", output]] }
        var lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.map { ["line"] + SpawnReplay.textFields($0) }
    }

    /// Returns the rows for every client in use, then the configstrings that changed since the last time.
    ///
    /// - Parameters:
    ///   - bridge: The server's state.
    ///   - playerChecksum: Returns the CRC-32 of an active client's player state as eight digits.
    /// - Returns: The rows.
    mutating func clients(of bridge: GameBridge, playerChecksum: (Int) -> String?) -> [[String]] {
        var rows: [[String]] = []
        for (number, client) in bridge.clients.enumerated() where client.connection != .free {
            let numbers: [Int32] = [
                Int32(client.connection.rawValue), client.rate, client.snapshotMsec, client.reliableSequence,
                client.reliableAcknowledge, client.reliableSent, client.lastClientCommand, client.messageAcknowledge,
                client.gamestateMessageNum, client.deltaMessage, client.lastCommand.serverTime, client.lastPacketTime,
                client.lastConnectTime, client.nextSnapshotTime, client.timeoutCount, client.nextReliableTime,
                client.channel.channel.outgoingSequence, client.channel.channel.incomingSequence,
            ]
            rows.append(["client", "\(number)"] + numbers.map { "\($0)" })
            rows.append(text("name", ["\(number)"], client.name))
            rows.append(text("userinfo", ["\(number)"], client.userInfo))
            var sequence = client.reliableAcknowledge &+ 1
            while sequence <= client.reliableSequence {
                rows.append(text("servercommand", ["\(number)", "\(sequence)"], client[command: sequence]))
                sequence &+= 1
            }
            if client.connection == .active, let checksum = playerChecksum(number) {
                rows.append(["player", "\(number)", checksum])
            }
        }
        // A server shut down has no clients, and id's harness then has no configstrings to compare.
        for index in 0..<ConfigurationStrings.count
        where !bridge.clients.isEmpty && bridge.configurationStrings[index] != written[index] {
            written[index] = bridge.configurationStrings[index]
            rows.append(text("configstring", ["\(index)"], written[index]))
        }
        return rows
    }

    /// Returns the CRC-32 of bytes as eight lower-case hexadecimal digits, as the harness's `Checksum` writes it.
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: The digits.
    static func checksum(of bytes: [UInt8]) -> String {
        var checksum = CRC32()
        checksum.update(with: bytes)
        return checksum.value.eightHexadecimalDigits
    }
}
