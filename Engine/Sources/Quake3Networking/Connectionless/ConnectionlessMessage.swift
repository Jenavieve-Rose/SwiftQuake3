// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A packet outside any connection: the requests and replies before one exists (`SV_ConnectionlessPacket` in
/// `sv_main.c`, `CL_ConnectionlessPacket` in `cl_main.c`).
///
/// It is the number -1 and a line of text, whose first word says what it is. Anyone can send one, and can put any
/// address on it. ``init(packet:from:)`` reads one and ``packet`` makes one.
///
/// Requests to and replies from the master servers aren't here; they belong to the server browser.
///
/// ```swift
/// transport.send(ConnectionlessMessage.challengeRequest(nil).packet, to: server)
/// ```
public enum ConnectionlessMessage: Equatable, Sendable {
    /// A client asks for a challenge, the first step of a connection (`getchallenge`). Protocol 71 adds a challenge
    /// of the client's own; protocol 68 has none.
    case challengeRequest(ChallengeRequest?)

    /// A client asks to join (`connect`).
    case connectionRequest(ConnectionRequest)

    /// A client asks for a server's main facts (`getinfo`). The server sends the text back, so that the client knows
    /// the reply is to its request.
    case informationRequest(challenge: String)

    /// A client asks for a server's settings and players (`getstatus`). The text comes back too.
    case statusRequest(challenge: String)

    /// Someone asks the server to run a console command (`rcon`).
    case remoteCommand(password: String, command: String)

    /// A server gives a client its challenge (`challengeResponse`).
    case challengeResponse(ChallengeResponse)

    /// A server lets a client in (`connectResponse`). Protocol 71 repeats the connection's challenge.
    case connectionResponse(challenge: Int32?)

    /// A server's main facts (`infoResponse`), which ``ServerInformation`` reads.
    case information(InfoString)

    /// A server's settings and players (`statusResponse`).
    case status(InfoString, players: [StatusPlayer])

    /// Text for the player's console, such as why a server refuses (`print`).
    case print(String)

    /// Text that the client sends back (`echo`).
    case echo(String)

    /// The other end doesn't know the connection that a packet was for (`disconnect`).
    case disconnection

    /// The bytes every such packet starts with: the number -1, which no channel uses as a sequence.
    static let mark = [UInt8](repeating: 0xFF, count: 4)

    /// Returns `true` if a packet is outside any connection; otherwise, `false`.
    ///
    /// ```swift
    /// if ConnectionlessMessage.isConnectionless(packet) { handle(ConnectionlessMessage(packet: packet, from: .client)) }
    /// ```
    ///
    /// - Parameter packet: The packet.
    /// - Returns: `true` if it starts with the number -1.
    public static func isConnectionless(_ packet: [UInt8]) -> Bool { packet.starts(with: mark) }
}

/// What a client of protocol 71 adds to its request for a challenge.
///
/// ```swift
/// ConnectionlessMessage.challengeRequest(ChallengeRequest(clientChallenge: 12, gameName: "Quake3Arena"))
/// ```
public struct ChallengeRequest: Equatable, Sendable {
    /// The name of this game.
    ///
    /// Servers of other games on the same engine refuse it.
    public static let gameName = "Quake3Arena"

    /// A number the client made up, which the server's answer has to repeat.
    public let clientChallenge: Int32

    /// The game the client plays.
    ///
    /// It is empty when the client didn't say.
    public let gameName: String

    /// Creates a request.
    ///
    /// - Parameters:
    ///   - clientChallenge: A number that others can't guess.
    ///   - gameName: The game the client plays, without spaces.
    public init(clientChallenge: Int32, gameName: String = Self.gameName) {
        self.clientChallenge = clientChallenge
        self.gameName = gameName
    }
}

/// A server's answer to a request for a challenge.
///
/// ```swift
/// let response = ChallengeResponse(challenge: 1366370681)
/// response.version  // nil: a server of protocol 68
/// ```
public struct ChallengeResponse: Equatable, Sendable {
    /// The number the client has to send with its request to join, which shows that it gets packets at its address.
    public let challenge: Int32

    /// The client's own number, from a server of protocol 71.
    public let clientChallenge: Int32?

    /// The version of the server's protocol, from one of protocol 71.
    public let version: Int32?

    /// Creates an answer.
    ///
    /// - Parameters:
    ///   - challenge: The number for the client.
    ///   - clientChallenge: The client's own number, or `nil` for protocol 68.
    ///   - version: The version of the server's protocol, or `nil` for protocol 68.
    public init(challenge: Int32, clientChallenge: Int32? = nil, version: Int32? = nil) {
        self.challenge = challenge
        self.clientChallenge = clientChallenge
        self.version = version
    }
}

/// A player in a server's status reply.
///
/// ```swift
/// StatusPlayer(score: 25, ping: 48, name: "UnnamedPlayer").line  // "25 48 \"UnnamedPlayer\"\n"
/// ```
public struct StatusPlayer: Equatable, Sendable {
    /// The player's score.
    public let score: Int32

    /// The delay to the player in milliseconds.
    public let ping: Int32

    /// The player's name, with its colour codes.
    public let name: String

    /// Creates a player.
    ///
    /// - Parameters:
    ///   - score: The player's score.
    ///   - ping: The delay to the player in milliseconds.
    ///   - name: The player's name.
    public init(score: Int32, ping: Int32, name: String) {
        self.score = score
        self.ping = ping
        self.name = name
    }

    /// The player's line in the reply, with its line break.
    var line: String { "\(score) \(ping) \"\(name)\"\n" }
}
