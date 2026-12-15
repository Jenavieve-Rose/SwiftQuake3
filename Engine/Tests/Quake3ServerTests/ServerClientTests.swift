// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Testing

@testable import Quake3Server

/// Tests of the server's clients against id's server: joining, commands, moves, drops and game states (7.4).
@Suite("Server clients", .tags(.parity))
struct ServerClientTests {
    @Test(
        "A loopback player joins q3dm1, moves, sends commands and leaves as it does with id's server",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailPlayerMatchesReference() async throws {
        let labels = try await Self.replayRetail("retail-clients.txt")
        #expect(labels["gamestate"] == 6)
    }

    /// Plays a retail capture of `server_clients.c` against the port and checks each step's rows.
    ///
    /// The steps that start the server compare only their own rows and the game's lines: id's capture links its
    /// client's channel code, which registers `sv_pure` a second time, so its own lines differ.
    ///
    /// ```swift
    /// let labels = try await ServerClientTests.replayRetail("retail-snapshots.txt")
    /// #expect(labels["toclient"] == 166)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The capture's file name in the fixtures.
    ///   - isParallel: Whether the server builds snapshots in parallel (`com_parallel`).
    /// - Returns: How many rows of each label the port wrote.
    /// - Throws: `EngineError` when the server fails, and other errors when the capture or a packet makes no
    ///   sense.
    static func replayRetail(_ name: String, isParallel: Bool = true) async throws -> [String: Int] {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var replay = ClientReplay(files: files, environment: ClientReplay.retailEnvironment)
        replay.isParallel = isParallel
        let trace = try ReferenceTrace(named: name)
        var labels: [String: Int] = [:]
        for step in trace.steps {
            let rows = try await replay.run(step)
            if step.verb == "serverinit" {
                #expect(rows.filter { $0.first != "line" } == step.rows.filter { $0.first != "line" }, "\(step)")
            } else if step.verb == "spawn" || (step.verb == "operator" && spawnsLevel(step.rows)) {
                #expect(ServerSpawnTests.gameLines(rows) == ServerSpawnTests.gameLines(step.rows), "\(step)")
                #expect(rows.filter { $0.first != "line" } == step.rows.filter { $0.first != "line" }, "\(step)")
            } else if step.verb == "operator" {
                let expected = step.rows.filter { !isFileNotice($0) }
                #expect(rows == expected, "\(step): \(firstDifference(rows, expected))")
            } else {
                #expect(rows == step.rows, "\(step): \(firstDifference(rows, step.rows))")
            }
            for row in rows { labels[row.first ?? "", default: 0] += 1 }
        }
        return labels
    }

    /// Returns `true` if id's rows of an operator's command show a level spawning; otherwise, `false`.
    ///
    /// A spawn prints the engine's lines about files and memory, which differ, so such steps are compared as
    /// `spawn` steps are: by the game's lines and the other rows.
    ///
    /// - Parameter rows: The rows id's server wrote for the step.
    /// - Returns: Whether one of them is the server's spawn heading.
    private static func spawnsLevel(_ rows: [[String]]) -> Bool {
        rows.contains(["line"] + SpawnReplay.textFields("------ Server Initialization ------"))
    }

    /// Returns `true` if a row is the notice id's file system prints for developers when it can't find a file;
    /// otherwise, `false`.
    ///
    /// `FS_FOpenFileRead` (`files.c`) prints "Can't find" and the name; the port's file system prints nothing
    /// (`Reference/DIFFERENCES.md`). The capture keeps only a line's length and checksum, so this matches the
    /// notice for the one missing map the commands capture asks for.
    ///
    /// - Parameter row: A row of id's capture.
    /// - Returns: Whether the row is that notice.
    private static func isFileNotice(_ row: [String]) -> Bool {
        let notice = SpawnReplay.textFields("Can't find maps/nosuchmap.bsp")
        return row == ["line"] + notice
    }

    @Test("Game states and their fragments are id's packets, byte for byte")
    func gameStatesMatchReference() throws {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        let bridge = harness.bridge
        var rows = ClientRows(isSummary: false)
        let trace = try ReferenceTrace(named: "server-game-state.txt")
        for step in trace.steps {
            var written: [[String]] = []
            let client = step.number(0)
            switch step.verb {
            case "serverinit": _ = bridge.takeOutput()
            case "fixture":
                try Self.buildFixture(
                    seed: Int32(step.number(0)), clients: step.number(1), every: step.number(2),
                    length: UInt32(step.number(3)), in: bridge)
            case "fixtureclient":
                bridge.clients[client] = ServerClient(address: .loopback, port: UInt16(step.number(1)), challenge: 0)
                bridge.clients[client].connection = .connected
                bridge.clients[client].gamestateMessageNum = -1
                bridge.clients[client].name = "fixture\(client)"
            case "servercommand":
                try bridge.sendServerCommand(step.field(1), to: client, in: &harness.machine)
                written = rows.lines(of: bridge.takeOutput()) + rows.clients(of: bridge) { _ in nil }
            case "gamestate":
                try bridge.sendGameState(to: client, in: &harness.machine)
                written = Self.packetRows(bridge.takeOutgoingPackets())
            case "nextfragment":
                if bridge.clients[client].channel.channel.hasUnsentFragments { bridge.transmitNextFragment(to: client) }
                written = Self.packetRows(bridge.takeOutgoingPackets())
            default: Issue.record("Unknown step \(step)")
            }
            #expect(written == step.rows, "\(step)")
        }
    }

    /// Returns where two lists of rows first differ, for a failure message.
    ///
    /// - Parameters:
    ///   - rows: The port's rows.
    ///   - expected: id's rows.
    /// - Returns: The first row that differs on each side, or the extra rows when one list is longer.
    private static func firstDifference(_ rows: [[String]], _ expected: [[String]]) -> String {
        guard let index = rows.indices.first(where: { $0 < expected.count && rows[$0] != expected[$0] }) else {
            return "port has \(rows.count) rows, id \(expected.count): \(rows.dropFirst(expected.count).first ?? []) "
                + "\(expected.dropFirst(rows.count).first ?? [])"
        }
        return "row \(index): port \(rows[index]), id \(expected[index])"
    }

    /// Returns the rows of packets: each one's size and bytes in hexadecimal.
    ///
    /// - Parameter packets: The packets.
    /// - Returns: The rows.
    private static func packetRows(_ packets: [ServerPacket]) -> [[String]] {
        packets.map { packet in
            [
                "packet", "\(packet.bytes.count)",
                packet.bytes.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined(),
            ]
        }
    }

    /// Gives the server the harness's made-up level (`BuildFixture`, `Reference/id/server_clients.c`).
    ///
    /// Every `every`th configstring holds 1 to `length` letters and every `every`th entity has a baseline with a
    /// kind and a model, and an origin when its number is a multiple of four. The numbers are id's `Q_rand`
    /// from `seed`, in the harness's order; the checksum feed is the last.
    ///
    /// - Parameters:
    ///   - seed: The seed.
    ///   - clients: The number of slots.
    ///   - every: The spacing of configstrings and baselines.
    ///   - length: The longest text of a configstring.
    ///   - bridge: The server's state.
    /// - Throws: `EngineError` when a configstring is too long.
    private static func buildFixture(
        seed: Int32, clients: Int, every: Int, length: UInt32, in bridge: GameBridge
    ) throws {
        var random = QuakeRandom(seed: seed)
        bridge.clients = Array(repeating: ServerClient(), count: clients)
        var strings = ConfigurationStrings()
        for index in 0..<ConfigurationStrings.count {
            let size = index % every == 0 ? 1 + ScriptedPlayer.draw(length, from: &random) : 0
            let letters = (0..<size).map { _ in UInt8(ascii: "a") + UInt8(ScriptedPlayer.draw(26, from: &random)) }
            _ = try strings.set(String(gameBytes: letters), at: index)
        }
        bridge.configurationStrings = strings
        var baselines = [EntityState?](repeating: nil, count: EntityState.maximumCount)
        for index in 1..<EntityState.maximumCount where index % every == 0 {
            var baseline = EntityState(number: Int32(index))
            baseline.entityType = Int32(ScriptedPlayer.draw(13, from: &random))
            baseline.modelIndex = Int32(ScriptedPlayer.draw(256, from: &random))
            if index % 4 == 0 {
                let x = Float(Int32(ScriptedPlayer.draw(8192, from: &random)) - 4096)
                let y = Float(Int32(ScriptedPlayer.draw(8192, from: &random)) - 4096)
                let z = Float(Int32(ScriptedPlayer.draw(8192, from: &random)) - 4096)
                baseline.origin = Vector3(x, y, z)
            }
            baselines[index] = baseline
        }
        bridge.baselines = baselines
        bridge.checksumFeed = random.next()
    }
}
