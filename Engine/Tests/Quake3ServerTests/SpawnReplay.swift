// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport
import Quake3VM

@testable import Quake3Server

/// Runs the steps of `retail-server.txt` on a ``GameServer`` and writes the rows that `Reference/server.py` keeps.
///
/// The steps are those of `Reference/id/server.c`: `force` sets a variable, `serverinit` registers the engine's
/// and the server's variables, and `spawn` loads a map and starts a level. Text the game wrote is in each row as
/// its length and the CRC-32 of its escaped form, as in the fixture.
///
/// ```swift
/// var replay = SpawnReplay(files: files)
/// let rows = try replay.run(step)
/// ```
struct SpawnReplay: ~Copyable {
    /// The game's files.
    let files: GameFileSystem

    /// The variables before the server is made.
    var variables = ConsoleVariables()

    /// The server, once `serverinit` made it.
    var server: GameServer?

    /// The clocks and checksum feed the server is made with.
    let environment: ServerEnvironment

    /// The engine's frame time when a map is spawned, which becomes the server id (`com_frameTime`).
    var frameTime: Int32 = 0

    /// How the game module runs: the bytecode interpreted, as id's oracle runs it, or the native port.
    var execution = VMExecution.interpreted

    /// Creates a replay with no server.
    ///
    /// - Parameters:
    ///   - files: The game's files, with id's archives only.
    ///   - environment: The clocks and checksum feed the server is made with.
    init(files: GameFileSystem, environment: ServerEnvironment = .stopped) {
        self.files = files
        self.environment = environment
    }

    /// Carries out a step and returns the rows it writes.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, as tab-separated fields.
    /// - Throws: `EngineError` when the server fails, as id's would.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "force", "user":
            // `force` sets as the engine does (`Cvar_Set`); `user` as the console does, which latches.
            let setter: ConsoleVariables.Setter = step.verb == "user" ? .player : .engine
            if server != nil {
                server?.variables = try Self.setting(
                    step.field(0), to: step.field(1), by: setter, in: server?.variables ?? variables)
            } else {
                variables = try Self.setting(step.field(0), to: step.field(1), by: setter, in: variables)
            }
            return []
        case "serverinit":
            try Self.registerHostVariables(in: &variables)
            try variables.register("vm_game", defaultValue: "1", flags: .archive)
            try variables.register("developer", defaultValue: "0", flags: .temporary)
            try variables.register("sv_running", defaultValue: "0", flags: .readOnly)
            let created = try GameServer(
                variables: variables, files: files, environment: environment, execution: execution)
            // What setting up printed belongs to this step, as id prints it when it happens.
            let printed = Self.lines(of: created.takeOutput())
            server = consume created
            return printed
        default:
            guard var running = server.take() else { return [] }
            do {
                try running.spawn(step.field(0), frameTime: frameTime)
            } catch {
                server = consume running
                throw error
            }
            let rows = Self.rows(of: &running)
            server = consume running
            return rows
        }
    }

    /// Returns variables with one set, as `Cvar_Set` does for the engine and `Cvar_Set2` without force for the
    /// console.
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    ///   - setter: Who sets it: the console's setting of a latched variable waits for the next level.
    ///   - variables: The variables.
    /// - Returns: The variables after the change.
    /// - Throws: `EngineError.fatal` when there is no room for the variable.
    private static func setting(
        _ name: String, to value: String, by setter: ConsoleVariables.Setter, in variables: ConsoleVariables
    ) throws -> ConsoleVariables {
        var variables = variables
        try variables.set(name, to: value, by: setter)
        return variables
    }

    /// Registers the engine's variables as the capture does (`RegisterHostVariables`, `Reference/id/host.c`).
    ///
    /// - Parameter variables: The variables.
    /// - Throws: `EngineError.fatal` when there is no room for them.
    static func registerHostVariables(in variables: inout ConsoleVariables) throws {
        let definitions: [(String, String, ConsoleVariableFlags)] = [
            ("dedicated", "0", .latched), ("com_maxfps", "85", .archive), ("timescale", "1", [.cheat, .systemInfo]),
            ("fixedtime", "0", .cheat), ("com_showtrace", "0", .cheat), ("viewlog", "0", .cheat),
            ("com_speeds", "0", []), ("timedemo", "0", .cheat), ("com_cameraMode", "0", .cheat),
            ("sv_running", "0", .readOnly), ("cl_running", "0", .readOnly), ("journal", "0", .initialisation),
            ("com_dropsim", "0", .cheat),
        ]
        for (name, value, flags) in definitions {
            try variables.register(name, defaultValue: value, flags: flags)
        }
        for name in ["dedicated", "viewlog"] {
            if let handle = variables.handle(of: name) { _ = variables.takeModification(of: handle) }
        }
    }

    /// The variables the capture writes after each spawn, in its order.
    static let writtenVariables = [
        "mapname", "sv_mapChecksum", "sv_serverid", "nextmap", "sv_paks", "sv_pakNames", "sv_referencedPaks",
        "sv_referencedPakNames", "g_gametype", "sv_running",
    ]

    /// Returns printed text as `line` rows: one for each line, as the capture's summary splits them.
    ///
    /// - Parameter text: The text, every line ending with a line feed.
    /// - Returns: The rows, each the line's length and CRC-32.
    static func lines(of text: String) -> [[String]] {
        text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map {
            ["line"] + textFields(String($0))
        }
    }

    /// Returns the rows the capture writes after a spawn (`WriteServer`, `Reference/id/server.c`).
    ///
    /// - Parameter server: The server.
    /// - Returns: What was printed as `line` rows, then the configstrings, the entities, the baselines, the
    ///   variables and the time.
    static func rows(of server: inout GameServer) -> [[String]] {
        var rows = lines(of: server.takeOutput())
        for index in 0..<ConfigurationStrings.count where !server.configurationString(at: index).isEmpty {
            rows.append(["configstring", "\(index)"] + textFields(server.configurationString(at: index)))
        }
        let bridge = server.bridge
        var linked = 0
        if let game = server.game.take() {
            linked = linkedCount(bridge.layout, in: game)
            server.game = consume game
        }
        rows.append([
            "entities", "\(bridge.layout.entityCount)", "\(linked)", "\(bridge.layout.entityStride)",
            "\(bridge.layout.playerStride)",
        ])
        for (number, baseline) in bridge.baselines.enumerated() {
            guard let baseline else { continue }
            var checksum = CRC32()
            checksum.update(with: baseline.memoryBytes)
            rows.append(["baseline", "\(number)", checksum.value.eightHexadecimalDigits])
        }
        for name in writtenVariables {
            rows.append(["variable", name] + textFields(server.variables.string(name)))
        }
        rows.append(["time", "\(server.time)", "\(bridge.state.rawValue)"])
        return rows
    }

    /// Returns the length and CRC-32 of a text's escaped form, the fields that stand for it in the fixture.
    ///
    /// - Parameter text: The text.
    /// - Returns: The length in escaped bytes, and the checksum as eight hexadecimal digits.
    static func textFields(_ text: String) -> [String] {
        let escaped = Array(ReferenceTrace.line(of: [text]).utf8)
        var checksum = CRC32()
        checksum.update(with: escaped)
        return ["\(escaped.count)", checksum.value.eightHexadecimalDigits]
    }

    /// Returns how many of the module's entities are linked.
    ///
    /// - Parameters:
    ///   - entities: Where they are, and how many the module uses.
    ///   - game: The module.
    /// - Returns: The count; an entity the module doesn't have doesn't count.
    static func linkedCount<Game: GameState & ~Copyable>(
        _ entities: GameStateLayout, in game: borrowing Game
    ) -> Int {
        (0..<entities.entityCount).count { number in
            guard let entity = try? game.entity(number, in: entities) else { return false }
            return game.number(.isLinked, at: entity) != 0
        }
    }
}

extension EntityState {
    /// The state as `entityState_t` lays it out in the game's memory: 52 words, read back by
    /// ``init(at:in:)``.
    var memoryBytes: [UInt8] {
        var writer = ByteWriter()
        for word in [number, entityType, entityFlags] { writer.write(word) }
        for trajectory in [position, rotation] {
            for word in [trajectory.kind, trajectory.time, trajectory.duration] { writer.write(word) }
            for vector in [trajectory.base, trajectory.delta] {
                for value in [vector.x, vector.y, vector.z] { writer.write(value) }
            }
        }
        writer.write(time)
        writer.write(time2)
        for vector in [origin, origin2, angles, angles2] {
            for value in [vector.x, vector.y, vector.z] { writer.write(value) }
        }
        for word in [
            otherEntity, otherEntity2, groundEntity, constantLight, loopSound, modelIndex, modelIndex2, clientNumber,
            frame, solid, event, eventParameter, powerups, weapon, legsAnimation, torsoAnimation, generic1,
        ] { writer.write(word) }
        return writer.bytes
    }
}
