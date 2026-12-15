// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport
import Quake3VM
import Synchronization
import Testing

@testable import Quake3Server

/// Plays a client script against the port's server, writing the rows the capture harness writes for id's
/// (`RunClientStep`, `Reference/id/server_clients.c`).
///
/// Setting up and spawning go through ``SpawnReplay``. The players are ``ScriptedPlayer``s on the loopback: a step
/// that sends hands the server every packet the players sent, then gives the player every packet the server sent,
/// then writes the clients. Printed text is written before each packet's row, as the harness writes it.
///
/// ```swift
/// var replay = ClientReplay(files: files, environment: ClientReplay.retailEnvironment)
/// for step in trace.steps { #expect(try await replay.run(step) == step.rows) }
/// ```
struct ClientReplay: ~Copyable {
    /// The replay that sets up the server and spawns maps.
    var spawn: SpawnReplay

    /// A Boolean value that indicates whether the server builds snapshots in parallel (`com_parallel`).
    var isParallel = true

    /// A Boolean value that indicates whether each active player's state is written as the checksum of its
    /// bytes in the module's memory, which only bytecode has.
    var writesPlayerChecksums = true

    /// The players, by number.
    private var players = [ScriptedPlayer?](repeating: nil, count: 8)

    /// The packets the players sent that the server hasn't had yet.
    private var toServer: [[UInt8]] = []

    /// The rows' writer, which remembers the configstrings it wrote.
    private var rows: ClientRows

    /// The rows of the step being run.
    private var written: [[String]] = []

    /// Creates a replay with no server.
    ///
    /// - Parameters:
    ///   - files: The game's files, with id's archives only.
    ///   - environment: The clocks and checksum feed of the server.
    ///   - isSummary: Whether game text becomes its length and CRC-32, as in a retail fixture.
    init(files: GameFileSystem, environment: ServerEnvironment, isSummary: Bool = true) {
        spawn = SpawnReplay(files: files, environment: environment)
        rows = ClientRows(isSummary: isSummary)
    }

    /// The environment of id's capture: a stopped clock, and the checksum feed `sv_init.c` draws when its `rand`
    /// is the harness's, `((rand() << 16) ^ rand()) ^ Com_Milliseconds()`.
    ///
    /// Each spawn draws the next two numbers, as id's `rand` goes on from one level to the next. Nothing else in
    /// the captures draws from it: their players connect over the loopback, which needs no challenge.
    static var retailEnvironment: ServerEnvironment {
        let random = Mutex(QuakeRandom(seed: 1999))
        return ServerEnvironment(
            milliseconds: { 0 }, now: { ServerEnvironment.stopped.now() },
            checksumFeed: {
                random.withLock { random in
                    let high = Int32(ScriptedPlayer.draw(1 << 16, from: &random) & 0x7FFF)
                    let low = Int32(ScriptedPlayer.draw(1 << 16, from: &random) & 0x7FFF)
                    return (high << 16) ^ low
                }
            })
    }

    /// Runs one step of the script.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, as tab-separated fields.
    /// - Throws: `EngineError` when the server fails, and other errors when the script or a packet makes no
    ///   sense.
    mutating func run(_ step: ReferenceTrace.Step) async throws -> [[String]] {
        written = []
        let player = step.number(0)
        if step.verb.hasPrefix("player") {
            try runPlayerStep(step)
            return written
        }
        if ["operator", "gamecommand", "execute"].contains(step.verb) {
            try runConsoleStep(step)
            return written
        }
        switch step.verb {
        case "force", "serverinit", "spawn": return try spawn.run(step)
        case "user":
            // The console's setting of a latched variable prints that it waits for the next level.
            _ = try spawn.run(step)
            if spawn.server != nil { try flush() }
        case "frametime": spawn.frameTime = Int32(step.number(0))
        case "serverframe":
            var server = try takeServer()
            server.isParallel = isParallel
            do { try await server.runFrame(milliseconds: Int32(step.number(1))) } catch {
                spawn.server = consume server
                throw error
            }
            spawn.server = consume server
            try deliver(to: player, losing: step.number(2) != 0)
        case "servertime": try withServer { $0.time = Int32(step.number(0)) }
        case "timeouts":
            try withServer { try $0.checkTimeouts() }
            try writeClients()
        case "servercommand":
            try withServer { try $0.sendServerCommand(step.field(1), to: player < 0 ? nil : player) }
            try writeClients()
        case "dropclient":
            try withServer { try $0.dropClient(player, reason: step.field(1)) }
            try writeClients()
        default: Issue.record("Unknown step \(step)")
        }
        return written
    }

    /// Runs one of the steps that change a scripted player: connecting, commands, buttons, angles, weapon and
    /// server identity, sending moves and sending the rest of a fragmented message.
    ///
    /// - Parameter step: The step, whose verb starts with `player`.
    /// - Throws: `EngineError` when the server fails, and other errors when a packet makes no sense.
    private mutating func runPlayerStep(_ step: ReferenceTrace.Step) throws {
        let player = step.number(0)
        switch step.verb {
        case "playerconnect":
            let port = UInt16(step.number(1))
            players[player] = ScriptedPlayer(port: port)
            toServer.append(try ScriptedPlayer.connectionPacket(userInfo: step.field(2), port: port))
            try deliver(to: player)
        case "playercommand": players[player]?.add(step.field(1))
        case "playerlose": players[player]?.loseCommands()
        case "playerbuttons": players[player]?.buttonMask = Int32(step.number(1))
        case "playerangles":
            let angles = SIMD3(Int32(step.number(1)), Int32(step.number(2)), Int32(step.number(3)))
            players[player]?.angles = step.fields.count < 4 ? nil : angles
        case "playerweapon":
            let weapon = step.number(1)
            players[player]?.weapon = weapon < 0 ? nil : UInt8(truncatingIfNeeded: weapon)
        case "playerserverid": players[player]?.serverID = Int32(step.number(1))
        case "playersend":
            guard var sender = players[player] else { return }
            toServer.append(
                try sender.send(
                    moves: step.number(1), isDelta: step.number(2) != 0, firstTime: Int32(step.number(3)),
                    step: Int32(step.number(4)), seed: Int32(step.number(5))))
            players[player] = sender
            try deliver(to: player)
        case "playerfragments":
            let bridge = try withServer { $0.bridge }
            let client = step.number(1)
            while bridge.clients[client].channel.channel.hasUnsentFragments { bridge.transmitNextFragment(to: client) }
            try deliver(to: player)
        default: Issue.record("Unknown step \(step)")
        }
    }

    /// Hands the server the players' packets, then the player the server's, then writes the clients
    /// (`DeliverToServer`, `DeliverToPlayer`).
    ///
    /// A lost packet is only written down, as a `lost` row: the player never reads it, so it goes on
    /// acknowledging the last message it had.
    ///
    /// - Parameters:
    ///   - player: The player that gets the server's packets.
    ///   - isLosing: Whether the player loses the server's packets instead.
    /// - Throws: `EngineError` when the server fails, and `MalformedDataError` for a message the player can't read.
    mutating func deliver(to player: Int, losing isLosing: Bool = false) throws {
        for packet in toServer {
            try flush()
            written.append(["toserver", "\(player)", "\(packet.count)", ClientRows.checksum(of: packet)])
            try withServer { try $0.receive(packet, from: .loopback) }
        }
        toServer = []
        for packet in try withServer({ $0.takeOutgoingPackets() }) {
            try flush()
            let label = isLosing ? "lost" : "toclient"
            written.append([label, "\(player)", "\(packet.bytes.count)", ClientRows.checksum(of: packet.bytes)])
            if isLosing {
                continue
            } else if ConnectionlessMessage.isConnectionless(packet.bytes) {
                let text = String(gameBytes: packet.bytes.dropFirst(4).prefix { $0 != 0 })
                written.append(rows.text("oob", ["\(player)"], text))
            } else if let state = try players[player]?.receive(packet.bytes) {
                try flush()
                let numbers = [
                    state.commandSequence, Int32(state.configurationStringCount), Int32(state.baselineCount),
                    state.client, state.checksumFeed, state.serverID,
                ]
                written.append(["gamestate", "\(player)"] + numbers.map { "\($0)" })
            }
        }
        try writeClients()
    }

    /// Writes what was printed, then every client in use and the configstrings that changed (`WriteClients`).
    ///
    /// - Throws: `EngineError.drop` when there is no server.
    private mutating func writeClients() throws {
        try flush()
        var server = try takeServer()
        let bridge = server.bridge
        var checksums: [Int: String] = [:]
        if writesPlayerChecksums, let game = server.game.take() {
            _ = game.withMemory { memory in
                for client in bridge.clients.indices where bridge.clients[client].connection == .active {
                    guard let player = try? memory.player(client, in: bridge.layout),
                        let bytes = try? memory.readBytes(
                            at: VMAddress(rawValue: player.rawValue), count: VMMemory.playerStateSize)
                    else { continue }
                    checksums[client] = ClientRows.checksum(of: bytes)
                }
            }
            server.game = consume game
        }
        spawn.server = consume server
        written += rows.clients(of: bridge) { checksums[$0] }
    }

    /// Writes what the server printed since the last time.
    ///
    /// - Throws: `EngineError.drop` when there is no server.
    private mutating func flush() throws {
        written += rows.lines(of: try withServer { $0.takeOutput() })
    }

    /// Runs work on the server and puts it back.
    ///
    /// - Parameter body: The work.
    /// - Returns: What the work returns.
    /// - Throws: `EngineError.drop` when there is no server, and whatever the work throws.
    mutating func withServer<Result>(_ body: (inout GameServer) throws -> Result) throws -> Result {
        var server = try takeServer()
        let result: Result
        do {
            result = try body(&server)
        } catch {
            spawn.server = consume server
            throw error
        }
        spawn.server = consume server
        return result
    }

    /// Takes the server out of the spawn replay; the caller puts it back.
    ///
    /// - Returns: The server.
    /// - Throws: `EngineError.drop` when there is none.
    private mutating func takeServer() throws(EngineError) -> GameServer {
        guard let server = spawn.server.take() else { throw .drop("The script has no server") }
        return server
    }
}
