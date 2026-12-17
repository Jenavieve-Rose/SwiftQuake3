// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport

@testable import Quake3Server

/// Plays the steps of `retail-bot-match.txt` on a ``GameServer`` and writes the rows that `Reference/bots_match.py`
/// keeps of id's match.
///
/// Setting up and spawning go through ``SpawnReplay``. The match's own steps are those of
/// `Reference/id/server_bots.c`: `botrandom` seeds the bot library's random numbers, `botcommand` runs a console
/// command such as the game's `addbot`, and `matchframes` runs the command buffer and a server frame again and
/// again, writing after each frame what the summary keeps of it.
///
/// ```swift
/// var replay = BotMatchReplay(files: files)
/// for step in trace.steps { let rows = try await replay.run(step) }
/// ```
struct BotMatchReplay: ~Copyable {
    /// The replay that sets up the server and spawns the map.
    var spawn: SpawnReplay

    /// The seed of the bot library's random numbers, which `botrandom` sets before the server exists.
    private var botSeed: UInt32 = 1

    /// Every how many frames the summary keeps the clients' rows (`CLIENT_EVERY`, `bots_match.py`).
    static let clientEvery = 10

    /// Every how many frames the summary keeps the entities' rows (`ENTITY_EVERY`, `bots_match.py`).
    static let entityEvery = 200

    /// Creates a replay with no server.
    ///
    /// - Parameter files: The game's files, with id's archives only.
    init(files: GameFileSystem) {
        spawn = SpawnReplay(files: files)
    }

    /// Carries out a step and returns the rows the summary keeps of it.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, as tab-separated fields.
    /// - Throws: `EngineError` when the server fails, as id's would.
    mutating func run(_ step: ReferenceTrace.Step) async throws -> [[String]] {
        switch step.verb {
        case "botrandom":
            botSeed = UInt32(step.number(0))
            return []
        case "frametime":
            spawn.frameTime = Int32(step.number(0))
            return []
        case "serverinit":
            let rows = try spawn.run(step)
            let seed = botSeed
            try withServer { server in
                server.bridge.bots.library.random = WindowsRandom(seed: seed)
                server.bridge.bots.commandLog = []
            }
            return rows
        case "botcommand":
            try execute(step.field(0))
            return try takeText()
        case "matchframes":
            return try await runFrames(step.number(0), milliseconds: Int32(step.number(1)))
        default:
            return try spawn.run(step)
        }
    }

    /// Runs the match's frames, as `matchframes` does, and returns the rows the summary keeps.
    ///
    /// - Parameters:
    ///   - count: How many frames.
    ///   - milliseconds: The time of each frame.
    /// - Returns: For each frame what was printed and the bots' commands, then the frame's row with the CRC-32 of
    ///   its state, the entities' and the clients' rows when the summary keeps them, and at the end the scores.
    /// - Throws: `EngineError` when the server fails.
    private mutating func runFrames(_ count: Int, milliseconds: Int32) async throws -> [[String]] {
        var rows: [[String]] = []
        var lastClients: [[String]] = []
        for frame in 0..<count {
            try executeQueuedCommands()
            guard var server = spawn.server.take() else { throw EngineError.drop("The script has no server") }
            do { try await server.runFrame(milliseconds: milliseconds) } catch {
                spawn.server = consume server
                throw error
            }
            spawn.server = consume server
            rows += try takeText()
            let state = try withServer { Self.state(of: &$0, frame: frame) }
            var checksum = CRC32()
            for row in state { checksum.update(with: Array((row.joined(separator: "\t") + "\n").utf8)) }
            rows.append(["frame", state[0][1], state[0][2], checksum.value.eightHexadecimalDigits])
            let isLast = frame == count - 1
            let clients = state.filter { $0.first == "client" }
            if frame % Self.entityEvery == 0 || isLast { rows += state.filter { $0.first == "entity" } }
            if frame % Self.clientEvery == 0 || isLast { rows += clients }
            lastClients = clients
        }
        rows += lastClients.map { ["score", $0[1], $0[$0.count - 1]] }
        return rows
    }

    /// Returns a frame's state as id's capture writes it (`WriteFrame`, `Reference/id/server_bots.c`).
    ///
    /// Each vector is three floats as their bits in hexadecimal. An entity is written when the game gave it a
    /// number or linked it, and entity 0 always; a client when its slot isn't free.
    ///
    /// - Parameters:
    ///   - server: The server.
    ///   - frame: The frame's number in the match.
    /// - Returns: The `frame` row, then the `entity` rows, then the `client` rows.
    static func state(of server: inout GameServer, frame: Int) -> [[String]] {
        var rows = [["frame", "\(frame)", "\(server.time)"]]
        let layout = server.bridge.layout
        let clients = server.bridge.clients
        guard let game = server.game.take() else { return rows }
        for index in 0..<layout.entityCount {
            guard let entity = try? game.entity(index, in: layout) else { continue }
            let state = game.entityState(at: entity)
            let isLinked = game.number(.isLinked, at: entity)
            if state.number == 0, isLinked == 0, index != 0 { continue }
            rows.append(
                [
                    "entity", "\(index)", "\(state.entityType)", "\(isLinked)", "\(state.position.kind)",
                    bits(state.position.base), bits(state.rotation.base),
                ])
        }
        for client in clients.indices where clients[client].connection != .free {
            guard let handle = try? game.player(client, in: layout) else { continue }
            let player = game.playerState(at: handle)
            rows.append(
                [
                    "client", "\(client)", "\(clients[client].connection.rawValue)", bits(player.origin),
                    bits(player.velocity), bits(player.viewAngles), "\(player.weapon)", "\(player.statistics[0])",
                    "\(player.persistent[0])",
                ])
        }
        server.game = consume game
        return rows
    }

    /// Returns a vector as id's capture writes it: each float's bits as eight hexadecimal digits.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The three numbers, separated by spaces.
    static func bits(_ vector: Vector3) -> String {
        [vector.x, vector.y, vector.z].map(\.bitPattern.eightHexadecimalDigits).joined(separator: " ")
    }

    /// Returns what was printed and the commands the bots ran since the last time, in the order id's capture
    /// writes them, as summary rows.
    ///
    /// - Returns: A `line` row for each printed line and a `botcommand` row for each command, with game text as
    ///   its length and CRC-32.
    /// - Throws: `EngineError.drop` when there is no server.
    private mutating func takeText() throws -> [[String]] {
        try withServer { server in
            var rows: [[String]] = []
            for record in server.bridge.bots.commandLog ?? [] {
                rows += SpawnReplay.lines(of: record.printedBefore)
                rows.append(["botcommand", "\(record.client)"] + SpawnReplay.textFields(record.command))
            }
            server.bridge.bots.commandLog = []
            return rows + SpawnReplay.lines(of: server.takeOutput())
        }
    }

    /// Runs the commands the game queued, as `Cbuf_Execute` does before each frame (`common.c`).
    ///
    /// - Throws: `EngineError` when the server fails.
    private mutating func executeQueuedCommands() throws {
        for command in try withServer({ $0.takeConsoleCommands() }) {
            for line in command.text.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
                try execute(String(line))
            }
        }
    }

    /// Runs a console line as `Cmd_ExecuteString` does: the server's commands, then a variable, then the game's.
    ///
    /// - Parameter line: The line.
    /// - Throws: `EngineError` when the server fails.
    private mutating func execute(_ line: String) throws {
        let frameTime = spawn.frameTime
        let arguments = CommandArguments(tokenizing: line)
        guard arguments.count > 0 else { return }
        try withServer { server in
            if try server.execute(arguments, frameTime: frameTime) { return }
            if server.variables.handle(of: arguments[0]) != nil {
                if arguments.count > 1 { try server.variables.set(arguments[0], to: arguments[1], by: .player) }
                return
            }
            _ = try server.runGameCommand(arguments)
        }
    }

    /// Runs work on the server and puts it back.
    ///
    /// - Parameter body: The work.
    /// - Returns: What the work returns.
    /// - Throws: `EngineError.drop` when there is no server, and whatever the work throws.
    private mutating func withServer<Result>(_ body: (inout GameServer) throws -> Result) throws -> Result {
        guard var server = spawn.server.take() else { throw EngineError.drop("The script has no server") }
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
}
