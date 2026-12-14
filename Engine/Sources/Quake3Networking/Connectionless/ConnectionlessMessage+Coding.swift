// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

/// Connectionless packets as bytes.
extension ConnectionlessMessage {
    /// The packet, ready to send (`NET_OutOfBandPrint` and `NET_OutOfBandData`, `net_chan.c`).
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    public var packet: [UInt8] {
        guard case .connectionRequest = self else { return Self.mark + text.gameBytes }
        // The first eight bytes of the text, up to the quote, are plain so that the server knows what it is.
        let bytes = text.gameBytes
        return Self.mark + bytes.prefix(Self.plainSize) + AdaptiveCompression.compress(Array(bytes.dropFirst(8)))
    }

    /// The number of bytes of a request to join that aren't compressed.
    private static let plainSize = 8

    /// The packet's text.
    private var text: String {
        switch self {
        case .challengeRequest(nil): "getchallenge"
        case .challengeRequest(let request?): "getchallenge \(request.clientChallenge) \(request.gameName)"
        case .connectionRequest(let request): "connect \"\(request.info.text)\""
        case .informationRequest(let challenge): challenge.isEmpty ? "getinfo" : "getinfo \(challenge)"
        case .statusRequest(let challenge): challenge.isEmpty ? "getstatus" : "getstatus \(challenge)"
        // This one is sent with its terminating zero.
        case .remoteCommand(let password, let command): "rcon \(password) \(command)\0"
        case .challengeResponse(let response):
            (["challengeResponse", "\(response.challenge)"]
                + [response.clientChallenge, response.version].compactMap { $0.map(String.init) })
                .joined(separator: " ")
        case .connectionResponse(let challenge): "connectResponse" + (challenge.map { " \($0)" } ?? "")
        case .information(let info): "infoResponse\n\(info.text)"
        case .status(let info, let players): "statusResponse\n\(info.text)\n\(players.map(\.line).joined())"
        case .print(let text): "print\n\(text)"
        case .echo(let text): "echo \(text)"
        case .disconnection: "disconnect"
        }
    }

    /// Reads a packet.
    ///
    /// The first word can be in any case. What the other end never sends is refused, so a client can't be made to
    /// answer for a server.
    ///
    /// ```swift
    /// guard let message = ConnectionlessMessage(packet: packet, from: .client) else { return }
    /// ```
    ///
    /// - Parameters:
    ///   - packet: The packet, with its -1.
    ///   - sender: The end that such a packet comes from: ``ConnectionEnd/client`` when this is a server.
    public init?(packet: [UInt8], from sender: ConnectionEnd) {
        guard Self.isConnectionless(packet) else { return nil }
        var body = Array(packet.dropFirst(Self.mark.count))
        if sender == .client, body.starts(with: Array("connect".utf8)) {
            let compressed = Array(body.dropFirst(Self.plainSize))
            body.removeLast(compressed.count)
            body += AdaptiveCompression.expand(
                compressed, limit: MessageWriter.maximumSize - Self.plainSize - Self.mark.count)
        }
        var reader = MessageReader(body, mode: .bytes)
        let words = CommandArguments(tokenizing: reader.readLine())
        switch sender {
        case .client: self.init(requestWords: words)
        case .server: self.init(replyWords: words, reader: &reader)
        }
    }

    /// Creates what a client sends from its words.
    ///
    /// - Parameter words: The packet's line.
    private init?(requestWords words: CommandArguments) {
        switch words[0].lowercasedASCII {
        case "getchallenge":
            self = .challengeRequest(
                words.count < 2
                    ? nil : ChallengeRequest(clientChallenge: words[1].integerPrefix, gameName: words[2]))
        case "connect":
            guard let info = try? InfoString(words[1]) else { return nil }
            self = .connectionRequest(ConnectionRequest(info: info))
        case "getinfo": self = .informationRequest(challenge: words[1])
        case "getstatus": self = .statusRequest(challenge: words[1])
        case "rcon": self = .remoteCommand(password: words[1], command: Self.remoteCommand(in: words.original))
        case "disconnect": self = .disconnection
        default: return nil
        }
    }

    /// Creates what a server sends from its words and the lines after them.
    ///
    /// - Parameters:
    ///   - words: The packet's first line.
    ///   - reader: A reader at the second.
    private init?(replyWords words: CommandArguments, reader: inout MessageReader) {
        switch words[0].lowercasedASCII {
        case "challengeresponse":
            self = .challengeResponse(
                ChallengeResponse(
                    challenge: words[1].integerPrefix,
                    clientChallenge: words[2].isEmpty ? nil : words[2].integerPrefix,
                    version: words[3].isEmpty ? nil : words[3].integerPrefix))
        case "connectresponse":
            self = .connectionResponse(challenge: words[1].isEmpty ? nil : words[1].integerPrefix)
        case "inforesponse":
            guard let info = try? InfoString(reader.readText()) else { return nil }
            self = .information(info)
        case "statusresponse":
            guard let info = try? InfoString(reader.readLine()) else { return nil }
            self = .status(info, players: Self.players(from: &reader))
        case "print": self = .print(reader.readText())
        case "echo": self = .echo(words[1])
        case "disconnect": self = .disconnection
        default: return nil
        }
    }

    /// Returns the command in a remote console packet as it was typed, which words would not keep
    /// (`SVC_RemoteCommand`, `sv_main.c`).
    ///
    /// - Parameter line: The packet's line.
    /// - Returns: What follows the password.
    private static func remoteCommand(in line: String) -> String {
        let space = UInt8(ascii: " ")
        let afterWord = line.gameBytes.dropFirst("rcon".count).drop { $0 == space }
        return String(gameBytes: afterWord.drop { $0 != space }.drop { $0 == space })
    }

    /// Reads the players of a status reply, up to an empty line (`CL_ServerStatusResponse`, `cl_main.c`).
    ///
    /// - Parameter reader: A reader at the first player.
    /// - Returns: The players.
    private static func players(from reader: inout MessageReader) -> [StatusPlayer] {
        var players: [StatusPlayer] = []
        while true {
            let line = reader.readLine()
            if line.isEmpty { return players }
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            var name = parts.count > 2 ? parts[2][...] : "unknown"
            if name.utf8.count > 1, name.hasPrefix("\""), name.hasSuffix("\"") { name = name.dropFirst().dropLast() }
            players.append(
                StatusPlayer(
                    score: parts[0].integerPrefix, ping: parts.count > 1 ? parts[1].integerPrefix : 0,
                    name: String(name)))
        }
    }
}
