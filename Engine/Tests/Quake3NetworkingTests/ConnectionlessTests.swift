// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Tests packets outside connections, addresses and the loopback without a capture.
@Suite("Packets outside connections")
struct ConnectionlessTests {
    /// Returns a packet of text.
    ///
    /// - Parameter text: The text after the -1.
    /// - Returns: The packet.
    private static func packet(_ text: String) -> [UInt8] { [255, 255, 255, 255] + text.gameBytes }

    @Test("Each end refuses what only the other one gets")
    func senders() {
        for text in ["getchallenge", "getinfo xxx", "getstatus", "rcon a b"] {
            #expect(ConnectionlessMessage(packet: Self.packet(text), from: .client) != nil)
            #expect(ConnectionlessMessage(packet: Self.packet(text), from: .server) == nil)
        }
        for text in ["challengeResponse 1", "connectResponse", "infoResponse\n\\a\\b", "statusResponse\n", "print\nx"] {
            #expect(ConnectionlessMessage(packet: Self.packet(text), from: .server) != nil)
            #expect(ConnectionlessMessage(packet: Self.packet(text), from: .client) == nil)
        }
        #expect(ConnectionlessMessage(packet: [1, 0, 0, 0], from: .client) == nil)
        #expect(ConnectionlessMessage(packet: Self.packet("").dropLast(), from: .client) == nil)
    }

    @Test("A remote command keeps its quotes and spaces")
    func remoteCommand() {
        let message = ConnectionlessMessage.remoteCommand(password: "secret", command: "set  a \"b  c\"")
        #expect(message.packet.last == 0)
        #expect(ConnectionlessMessage(packet: message.packet, from: .client) == message)
        #expect(
            ConnectionlessMessage(packet: Self.packet("rcon   secret   status"), from: .client)
                == .remoteCommand(password: "secret", command: "status"))
        #expect(
            ConnectionlessMessage(packet: Self.packet("rcon"), from: .client)
                == .remoteCommand(password: "", command: ""))
    }

    @Test("A status reply gives the players, also those whose names have spaces")
    func status() throws {
        let players = [
            StatusPlayer(score: -3, ping: 999, name: "^1Red  name"), StatusPlayer(score: 25, ping: 0, name: ""),
        ]
        let info = try InfoString("\\mapname\\q3dm1\\sv_hostname\\A server")
        let message = ConnectionlessMessage.status(info, players: players)
        #expect(ConnectionlessMessage(packet: message.packet, from: .server) == message)
        let short = ConnectionlessMessage(packet: Self.packet("statusResponse\n\\a\\b\n7\n"), from: .server)
        #expect(short == .status(try InfoString("\\a\\b"), players: [StatusPlayer(score: 7, ping: 0, name: "unknown")]))
    }

    @Test("A request to join that is made up, cut or too large gives no more than it holds")
    func madeUpRequests() throws {
        let info = try InfoString("\\name\\Player\\rate\\25000")
        let request = ConnectionRequest(userInfo: info, version: 68, port: 65535, challenge: .min)
        #expect(request.port == 65535)
        #expect(request.challenge == .min)
        let packet = ConnectionlessMessage.connectionRequest(request).packet
        #expect(ConnectionlessMessage(packet: packet, from: .client) == .connectionRequest(request))
        for count in 0..<packet.count { _ = ConnectionlessMessage(packet: Array(packet.prefix(count)), from: .client) }
        var generator = SeededGenerator(seed: 3)
        for _ in 0..<300 {
            let noise = (0..<400).map { _ in UInt8.random(in: 0...255, using: &generator) }
            if case .connectionRequest(let request) = ConnectionlessMessage(
                packet: Array(packet.prefix(12)) + noise, from: .client)
            {
                #expect(request.info.text.count < 1024)
            }
        }
    }

    @Test("What a server of protocol 71 adds is there only when the server sent it")
    func additions() throws {
        var information = ServerInformation()
        information.challenge = "xxx"
        information.hostName = "A server"
        information.gameFolder = "missionpack"
        information.minimumPing = 20
        #expect(ServerInformation(info: information.info) == information)
        #expect(information.info.value(forKey: "gamename") == nil)
        information.additions = .init(humanCount: 3, needsPassword: true)
        #expect(information.info.value(forKey: "gamename") == "Quake3Arena")
        #expect(ServerInformation(info: information.info) == information)
    }

    @Test("Addresses compare with and without their ports")
    func addresses() throws {
        let first = try #require(NetworkAddress("10.0.0.1:1"))
        let second = try #require(NetworkAddress("10.0.0.1:2"))
        #expect(first != second)
        #expect(first.hasSameHost(as: second))
        let local = try #require(NetworkAddress("[fe80::1%lo0]:1"))
        #expect(local.hasSameHost(as: try #require(NetworkAddress("[fe80::1]:9"))))
        #expect(!local.hasSameHost(as: first))
        #expect(NetworkAddress.loopback.hasSameHost(as: .loopback))
        #expect(!NetworkAddress.bot.hasSameHost(as: .bot))
        #expect(NetworkAddress.bot.description == "bot")
        #expect(NetworkAddress.ipv4Broadcast(port: 27960).description == "255.255.255.255:27960")
        #expect(NetworkAddress.ipv6Multicast(port: 5).description == "[ff04::696f:7175:616b:6533]:5")
        #expect(NetworkAddress("[fe80::1%nowhere0]:1") == nil)
        #expect(NetworkAddress.ipv6(SIMD16(repeating: 0), scope: 99999, port: 1).description == "[::%99999]:1")
        for text in ["", ":", "[", "[]", "]", "server.example", "quake", "[1.2.3.4]:5", "1.2.3.4.5"] {
            #expect(NetworkAddress(text) == nil, "\(text)")
        }
    }

    @Test("The loopback keeps the last 16 packets for each end, in order")
    func loopback() {
        let loopback = LoopbackTransport()
        #expect(loopback.receive(at: .server) == nil)
        for number in 0..<20 as Range<UInt8> { loopback.send([number], from: .client) }
        loopback.send([99], from: .server)
        for number in 4..<20 as Range<UInt8> { #expect(loopback.receive(at: .server) == [number]) }
        #expect(loopback.receive(at: .server) == nil)
        #expect(loopback.receive(at: .client) == [99])
        #expect(loopback.receive(at: .client) == nil)
    }
}
