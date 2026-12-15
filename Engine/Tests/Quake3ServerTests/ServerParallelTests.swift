// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Testing

@testable import Quake3Server

/// Tests of building and encoding snapshots in parallel (7.8, D-11).
@Suite("Parallel snapshots")
struct ServerParallelTests {
    @Test(
        "64 players on q3dm1 for 200 frames get the same packets with com_parallel 0 and 1",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func crowdGetsTheSamePacketsInBothModes() async throws {
        let serial = try await Crowd.play(isParallel: false)
        let parallel = try await Crowd.play(isParallel: true)
        #expect(serial.count == Crowd.playerCount)
        // Every player that stays is sent most frames' snapshots; its rate holds some back. Once a dropped player's
        // slot is freed, each packet it goes on sending is answered out of band with `disconnect`.
        let dropped = [Crowd.leaving, Crowd.kicked]
        #expect(serial.indices.filter { !dropped.contains($0) }.allSatisfy { serial[$0].count > Crowd.frameCount / 2 })
        #expect(dropped.allSatisfy { serial[$0].last.map(ConnectionlessMessage.isConnectionless) == true })
        // The players see one another: a whole snapshot with the others in view is long.
        #expect(serial.joined().map(\.count).max() ?? 0 > 1000)
        #expect(serial == parallel)
    }

    @Test(
        "64 players' snapshots are id's",
        .disabled("Needs Phase 15: a client beyond the loopback needs the challenge that 15.2 gives (ledger L-2)"))
    func crowdMatchesReference() {}
}

/// Scripted players filling `q3dm1`, each from its own address, for the parallel snapshot test.
///
/// The port lets only the loopback connect until Phase 15 gives challenges, so each player connects over the
/// loopback and its slot is then given an address of its own, as `SV_PacketEvent` (`sv_main.c`) follows a client
/// whose port is translated. From there every packet goes to and from that address, and the rate of each player
/// holds back some of its snapshots.
///
/// ```swift
/// let packets = try await Crowd.play(isParallel: true)
/// ```
enum Crowd {
    /// The number of players: a full server.
    static let playerCount = 64

    /// The number of server frames played after everyone has joined.
    static let frameCount = 200

    /// The player that asks to leave at frame 50.
    static let leaving = 5

    /// The player the operator kicks at frame 80.
    static let kicked = 12

    /// Plays the crowd and returns every packet each player was sent.
    ///
    /// Each frame, every player sends three moves drawn from its own seed, the server runs 50 milliseconds, and
    /// each player reads what it was sent. Two players are dropped on the way (A7.3): one sends `disconnect` at frame
    /// 50, and the operator kicks another at frame 80. Both go on sending, as a client that hasn't heard yet would.
    ///
    /// - Parameter isParallel: Whether the server builds snapshots in parallel (`com_parallel`).
    /// - Returns: The packets, by player, in the order they were sent.
    /// - Throws: `EngineError` when the server fails, and other errors when a player can't read a packet.
    static func play(isParallel: Bool) async throws -> [[[UInt8]]] {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var spawn = SpawnReplay(files: files, environment: ClientReplay.retailEnvironment)
        let script = [
            "> force\tbot_enable\t0", "> force\tdedicated\t1", "> force\tsv_pure\t0",
            "> force\tsv_maxclients\t\(playerCount)", "> serverinit", "> spawn\tq3dm1",
        ]
        spawn.frameTime = 5000
        for step in ReferenceTrace(lines: script.map { Substring($0) }).steps { _ = try spawn.run(step) }
        guard var server = spawn.server.take() else { throw EngineError.drop("The crowd has no server") }
        server.isParallel = isParallel
        var players: [ScriptedPlayer] = []
        var received = [[[UInt8]]](repeating: [], count: playerCount)
        for number in 0..<playerCount {
            players.append(try join(number, to: &server))
            try deliver(server.takeOutgoingPackets(), to: &players, keeping: &received)
            try players[number].enterWorld(as: number, on: &server, at: 300)
            try deliver(server.takeOutgoingPackets(), to: &players, keeping: &received)
        }
        received = [[[UInt8]]](repeating: [], count: playerCount)
        for frame in 0..<frameCount {
            // Two players leave mid-game: one asks to, one is kicked by the operator.
            if frame == 50 { players[leaving].add("disconnect") }
            if frame == 80 {
                _ = try server.execute(CommandArguments(tokenizing: "clientkick \(kicked)"), frameTime: 0)
            }
            for number in players.indices {
                let packet = try players[number].send(
                    moves: 3, isDelta: true, firstTime: 318 + Int32(frame) * 50, step: 16,
                    seed: Int32(number * 1000 + frame))
                try server.receive(packet, from: address(of: number))
            }
            try deliver(server.takeOutgoingPackets(), to: &players, keeping: &received)
            try await server.runFrame(milliseconds: 50)
            try deliver(server.takeOutgoingPackets(), to: &players, keeping: &received)
        }
        return received
    }

    /// Connects a player over the loopback, gives its slot the player's own address, and has it take the game
    /// state.
    ///
    /// - Parameters:
    ///   - number: The player's number, which is also its slot.
    ///   - server: The server.
    /// - Returns: The player.
    /// - Throws: `EngineError` when the server fails, and other errors when a packet can't be made.
    private static func join(_ number: Int, to server: inout GameServer) throws -> ScriptedPlayer {
        let port = UInt16(3000 + number)
        let info = "\\name\\Player\(number)\\rate\\\(8000 + number * 500)\\snaps\\20\\model\\sarge"
        try server.receive(try ScriptedPlayer.connectionPacket(userInfo: info, port: port), from: .loopback)
        _ = server.takeOutgoingPackets()
        server.bridge.clients[number].address = address(of: number)
        var player = ScriptedPlayer(port: port)
        let first = try player.send(moves: 0, isDelta: false, firstTime: 0, step: 0, seed: 0)
        try server.receive(first, from: address(of: number))
        let bridge = server.bridge
        while bridge.clients[number].channel.channel.hasUnsentFragments { bridge.transmitNextFragment(to: number) }
        return player
    }

    /// Hands each packet to the player at its address, and keeps the packets that aren't out-of-band.
    ///
    /// - Parameters:
    ///   - packets: The server's packets.
    ///   - players: The players, by number.
    ///   - received: Each player's packets so far.
    /// - Throws: `MalformedDataError` when a player can't read a packet.
    private static func deliver(
        _ packets: [ServerPacket], to players: inout [ScriptedPlayer], keeping received: inout [[[UInt8]]]
    ) throws {
        for packet in packets {
            guard let number = (0..<players.count).first(where: { address(of: $0) == packet.address }) else {
                continue
            }
            received[number].append(packet.bytes)
            if !ConnectionlessMessage.isConnectionless(packet.bytes) { _ = try players[number].receive(packet.bytes) }
        }
    }

    /// Returns a player's address: one of the documentation addresses (RFC 5737), so not a local one.
    ///
    /// - Parameter number: The player's number.
    /// - Returns: The address, `198.51.100.n` with a port of its own.
    static func address(of number: Int) -> NetworkAddress {
        .ipv4(SIMD4(198, 51, 100, UInt8(number + 1)), port: UInt16(27_960 + number))
    }
}

extension ScriptedPlayer {
    /// Sends the player's first move once it has the game state, which brings it into the world.
    ///
    /// - Parameters:
    ///   - number: The player's number in the crowd, which is also its move's seed.
    ///   - server: The server.
    ///   - time: The move's time, in milliseconds.
    /// - Throws: `EngineError` when the server fails, and other errors when the packet can't be made.
    fileprivate mutating func enterWorld(as number: Int, on server: inout GameServer, at time: Int32) throws {
        let packet = try send(moves: 1, isDelta: false, firstTime: time, step: 16, seed: Int32(number))
        try server.receive(packet, from: Crowd.address(of: number))
    }
}
