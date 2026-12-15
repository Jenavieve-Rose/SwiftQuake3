// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// Walks the client's connection states over the internet with a scripted server (T8.1).
///
/// The expectations follow `CL_Connect_f`, `CL_CheckForResend`, `CL_ConnectionlessPacket` and `CL_CheckTimeout`
/// in id's `cl_main.c`: a challenge request every three seconds while connecting, a connection request every
/// three seconds once challenged, a refusal that is shown and retried, stray answers ignored, and a silent server
/// dropped after `cl_timeout` seconds and five more frames.
@Suite("Connection states")
struct ConnectionStateTests {
    /// The scripted server's address.
    static let server = NetworkAddress.ipv4([192, 0, 2, 1], port: NetworkAddress.standardPort)

    @Test(
        "A connect challenges, retries every three seconds, connects, and times out (T8.1)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func connectsAndTimesOut() throws {
        let replay = try Self.startedClient()
        let client = replay.client
        try Self.connect(client)
        #expect(client.state == .connecting)
        #expect(try Self.sent(by: client) == ["getchallenge"])
        try Self.run(client, frames: 59)
        #expect(try Self.sent(by: client).isEmpty)
        try Self.run(client, frames: 1)
        #expect(try Self.sent(by: client) == ["getchallenge"])
        #expect(client.connection.connectPacketCount == 2)

        try client.receive(Self.packet(.challengeResponse(ChallengeResponse(challenge: 1234))), from: Self.server)
        #expect(client.state == .challenging)
        #expect(client.connection.challenge == 1234)
        try Self.run(client, frames: 1)
        #expect(try Self.sent(by: client) == ["connect 1234 1999"])

        // A second challenge answer and a connection answer from elsewhere are ignored.
        try client.receive(Self.packet(.challengeResponse(ChallengeResponse(challenge: 99))), from: Self.server)
        #expect(client.connection.challenge == 1234)
        let stranger = NetworkAddress.ipv4([198, 51, 100, 7], port: NetworkAddress.standardPort)
        try client.receive(Self.packet(.connectionResponse(challenge: nil)), from: stranger)
        #expect(client.state == .challenging)
        #expect(client.takeOutput().contains("connectResponse from a different address.  Ignored.\n"))

        try client.receive(Self.packet(.connectionResponse(challenge: nil)), from: Self.server)
        #expect(client.state == .connected)
        try client.receive(Self.packet(.connectionResponse(challenge: nil)), from: Self.server)
        #expect(client.takeOutput().contains("Dup connect received.  Ignored.\n"))

        // With `cl_timeout 1`, a second of silence and five more frames drop the server.
        try client.setVariable("cl_timeout", to: "1")
        try Self.run(client, frames: 25)
        #expect(client.state == .connected)
        try Self.run(client, frames: 1)
        #expect(client.state == .disconnected)
        #expect(client.takeOutput().contains("\nServer connection timed out.\n"))
    }

    @Test(
        "A refusal is shown and the request goes on, and a challenge answer while idle is ignored (T8.1)",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func refusalsAreShownAndRetried() throws {
        let replay = try Self.startedClient()
        let client = replay.client
        try client.receive(Self.packet(.challengeResponse(ChallengeResponse(challenge: 5))), from: Self.server)
        #expect(client.state == .disconnected)
        #expect(client.takeOutput().contains("Unwanted challenge response received.  Ignored.\n"))
        try client.receive(Self.packet(.connectionResponse(challenge: nil)), from: Self.server)
        #expect(client.takeOutput().contains("connectResponse packet while not connecting.  Ignored.\n"))

        try Self.connect(client)
        try client.receive(Self.packet(.challengeResponse(ChallengeResponse(challenge: 5))), from: Self.server)
        _ = try Self.sent(by: client)
        try Self.run(client, frames: 1)
        #expect(try Self.sent(by: client).count == 1)
        try client.receive(Self.packet(.print("Server is full.\n")), from: Self.server)
        #expect(client.connection.serverMessage == "Server is full.\n")
        #expect(client.takeOutput().contains("Server is full.\n"))
        #expect(client.state == .challenging)
        try Self.run(client, frames: 60)
        #expect(try Self.sent(by: client).count == 1)

        // `disconnect` ends the frame as id's `Com_Error( ERR_DISCONNECT )` does; the host then recovers.
        do {
            try client.shell.executeNow("disconnect")
            Issue.record("disconnect returned")
        } catch {
            #expect(error == .disconnect("Disconnected from server"))
            try client.recover(from: error)
        }
        #expect(client.state == .disconnected)
        try client.shell.executeNow("connect not..an..address")
        #expect(client.state == .disconnected)
        #expect(client.takeOutput().contains("Bad server address\n"))
    }

    /// Returns a client started on the retail data, with nothing on screen but the main menu.
    ///
    /// - Returns: The replay that owns the client and its recordings.
    /// - Throws: An error when the data can't be linked or the client can't start.
    static func startedClient() throws -> ClientReplay {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let replay = try ClientReplay(files: files, keepsCalls: false)
        try replay.client.start()
        _ = replay.client.takeOutput()
        _ = replay.client.takeOutgoingPackets()
        return replay
    }

    /// Runs `connect` to the scripted server and the frame that sends the first request.
    ///
    /// - Parameter client: The client.
    /// - Throws: `EngineError` when the client stops.
    static func connect(_ client: GameClient) throws {
        try client.shell.executeNow("connect 192.0.2.1")
        try run(client, frames: 1)
    }

    /// Runs frames of 50 milliseconds.
    ///
    /// - Parameters:
    ///   - client: The client.
    ///   - frames: How many frames to run.
    /// - Throws: `EngineError` when the client stops.
    static func run(_ client: GameClient, frames: Int) throws {
        for _ in 0..<frames { try client.runFrame(milliseconds: 50) }
    }

    /// Returns the text of the connectionless packets the client sent to the server since the last call, and
    /// checks that it sent nothing else.
    ///
    /// - Parameter client: The client.
    /// - Returns: `getchallenge` for a challenge request, and `connect` with the user information's `challenge` and
    ///   `qport` for a connection request.
    /// - Throws: An error when a packet went elsewhere, isn't connectionless or is some other request.
    static func sent(by client: GameClient) throws -> [String] {
        try client.takeOutgoingPackets().map { packet, address in
            #expect(address == server)
            switch try #require(ConnectionlessMessage(packet: packet, from: .client)) {
            case .challengeRequest: return "getchallenge"
            case .connectionRequest(let request):
                let challenge = request.info.value(forKey: "challenge") ?? ""
                return "connect \(challenge) \(request.info.value(forKey: "qport") ?? "")"
            default:
                Issue.record("Unexpected packet \(packet)")
                return ""
            }
        }
    }

    /// Returns the packet a server sends for a message.
    ///
    /// - Parameter message: The message.
    /// - Returns: The packet, starting with -1.
    static func packet(_ message: ConnectionlessMessage) -> [UInt8] { message.packet }
}
