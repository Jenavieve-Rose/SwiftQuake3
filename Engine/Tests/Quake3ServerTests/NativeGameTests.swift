// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests that the native game module does what the retail bytecode does (T7.9, design doc D-5).
@Suite("Native game module")
struct NativeGameTests {
    @Test(
        "The room starts, runs, takes console commands, restarts and hits the time limit as the bytecode does",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func roomMatchesBytecode() async throws {
        let bytecode = try await ModuleComparison.play(.interpreted)
        let native = try await ModuleComparison.play(.native)
        #expect(bytecode.contains { $0.contains { $0.hasSuffix("Timelimit hit.") } })
        for (index, row) in bytecode.enumerated() where index < native.count && native[index] != row {
            Issue.record("Row \(index): bytecode \(row), native \(native[index])")
            break
        }
        #expect(native.count == bytecode.count)
    }
}

/// The room played the same way by a server running either game module, for ``NativeGameTests``.
///
/// The room is the collision trace's map, loose in a workspace that otherwise has only id's archives; its only
/// entity is the world. The script covers what step 7.7b ports: `G_InitGame` with warm-up and bans, frames,
/// tracked variables, the module's console commands, a `map_restart`, and the time limit with its log.
///
/// ```swift
/// let rows = try await ModuleComparison.play(.native)
/// ```
enum ModuleComparison {
    /// The lines the engine prints only while it loads bytecode, which the native module has no use for.
    static let loadingPrefixes = ["Loading vm file", "VM_Restart()", "VM file "]

    /// The variables written after each step: those the module sets, and the server's own.
    static let variableNames = [
        "g_gametype", "g_banIPs", "g_needpass", "g_gravity", "g_restarted", "g_enableDust", "g_enableBreath",
        "session", "gamename", "gamedate", "sv_mapname", "mapname", "sv_serverid", "nextmap",
    ]

    /// Returns a server, with no level yet, whose workspace holds id's archives and the room.
    ///
    /// The server is dedicated, with bots and pure checks off, warm-up on, a time limit of one minute, a
    /// message of the day, and three bans.
    ///
    /// ```swift
    /// let workspace = try TemporaryWorkspace()
    /// var server = try ModuleComparison.makeServer(.native, in: workspace)
    /// try server.spawn("room", frameTime: 0)
    /// ```
    ///
    /// - Parameters:
    ///   - execution: How the game module runs.
    ///   - workspace: The workspace, which must outlive the server.
    /// - Returns: The server.
    /// - Throws: `EngineError` when the server can't start, the file system's error when the room can't be
    ///   written, and `CocoaError` without retail data.
    static func makeServer(_ execution: VMExecution, in workspace: TemporaryWorkspace) throws -> GameServer {
        let folders = try workspace.linkRetailArchives()
        let neighbour = #filePath.replacingOccurrences(of: "Quake3ServerTests", with: "Quake3CollisionTests")
        let trace = try ReferenceTrace(named: "collision.txt", besideTestFile: neighbour)
        let room = try #require(trace.steps.first { $0.verb == "loose" && $0.field(0).hasSuffix("maps/room.bsp") })
        try workspace.write(Data(room.field(1).gameBytes.dropFirst()), to: "data/baseq3/maps/room.bsp")
        var variables = ConsoleVariables()
        try SpawnReplay.registerHostVariables(in: &variables)
        try variables.register("vm_game", defaultValue: "1", flags: .archive)
        try variables.register("developer", defaultValue: "0", flags: .temporary)
        try variables.register("sv_running", defaultValue: "0", flags: .readOnly)
        for (name, value) in [
            ("bot_enable", "0"), ("sv_pure", "0"), ("dedicated", "1"), ("g_doWarmup", "1"),
            ("g_banIPs", "10.0.0.* 1.2.3.4  5.6"), ("timelimit", "1"), ("g_motd", "Welcome"),
        ] {
            try variables.set(name, to: value, by: .engine)
        }
        return try GameServer(
            variables: variables, files: try GameFileSystem(folders: folders),
            environment: ClientReplay.retailEnvironment, execution: execution)
    }

    /// Plays the script and returns every row it wrote.
    ///
    /// - Parameter execution: How the game module runs.
    /// - Returns: The rows: for each step its name, then what was printed, the configuration strings, the
    ///   variables, and each entity's and player's state; the log comes last.
    /// - Throws: `EngineError` when the server fails, and the file system's error when the room can't be written.
    static func play(_ execution: VMExecution) async throws -> [[String]] {
        let workspace = try TemporaryWorkspace()
        var server = try makeServer(execution, in: workspace)
        let root = workspace.root.path(percentEncoded: false)
        var rows = [["step", "serverinit"]] + state(of: &server, root: root)
        try server.spawn("room", frameTime: 0)
        rows += [["step", "spawn"]] + state(of: &server, root: root)
        rows += try await frames(5, of: &server, named: "start", root: root)
        for line in [
            "game_memory", "addip 192.168.*.7", "listip", "removeip 1.2.3.4", "removeip 9.9.9.9", "addip x.1",
            "addip", "say hello there", "unknown words here", "entitylist", "forceteam 9 free", "forceteam 99 red",
            "forceteam nobody spectator",
        ] {
            let ran = try server.runGameCommand(CommandArguments(tokenizing: line))
            rows += [["command", line, "\(ran)"]] + state(of: &server, root: root)
        }
        try server.variables.set("fraglimit", to: "30", by: .engine)
        try server.variables.set("g_doWarmup", to: "0", by: .engine)
        rows += try await frames(2, of: &server, named: "fraglimit", root: root)
        _ = try server.execute(CommandArguments(tokenizing: "map_restart 0"), frameTime: 1000)
        rows += [["step", "map_restart"]] + state(of: &server, root: root)
        var frameCount = 0
        while frameCount < 700 && !rows.contains(where: { $0.contains { $0.hasSuffix("Timelimit hit.") } }) {
            rows += try await frames(1, of: &server, named: "until the time limit", root: root)
            frameCount += 1
        }
        try server.shutDown("end\n")
        rows += [["step", "shutdown"]] + state(of: &server, root: root)
        let log = (try? Data(contentsOf: workspace.root.appending(path: "home/baseq3/games.log"))) ?? Data()
        rows.append(["log"] + String(gameBytes: Array(log)).split(separator: "\n").map(String.init))
        return rows
    }

    /// Runs server frames of 100 milliseconds and returns the state after each.
    ///
    /// - Parameters:
    ///   - count: How many frames.
    ///   - server: The server.
    ///   - name: What the frames are for, which starts their rows.
    ///   - root: The workspace's folder, which printed paths name.
    /// - Returns: The rows.
    /// - Throws: `EngineError` when the server fails.
    static func frames(
        _ count: Int, of server: inout GameServer, named name: String, root: String
    ) async throws -> [[String]] {
        var rows: [[String]] = []
        for frame in 0..<count {
            try await server.runFrame(milliseconds: 100)
            rows += [["frame", name, "\(frame)"]] + state(of: &server, root: root)
        }
        return rows
    }

    /// Returns what the server printed and holds, and the state of each entity and player of its module.
    ///
    /// - Parameters:
    ///   - server: The server.
    ///   - root: The workspace's folder, which printed paths name; it is written as `<root>`, since each run has
    ///     its own.
    /// - Returns: The rows. The engine's lines about loading bytecode are left out, which the native module has
    ///   no use for.
    static func state(of server: inout GameServer, root: String) -> [[String]] {
        var rows = server.takeOutput().split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            .filter { line in !loadingPrefixes.contains { line.hasPrefix($0) } }
            .map { ["line", $0.replacingOccurrences(of: root, with: "<root>/")] }
        for index in 0..<ConfigurationStrings.count where !server.configurationString(at: index).isEmpty {
            rows.append(["configstring", "\(index)", withoutReferencedPaks(server.configurationString(at: index))])
        }
        for name in variableNames {
            rows.append(["variable", name, server.variables.string(name)])
        }
        let layout = server.bridge.layout
        rows.append(["entities", "\(layout.entityCount)"])
        guard let game = server.game.take() else { return rows }
        for number in 0..<layout.entityCount {
            guard let entity = try? game.entity(number, in: layout) else {
                rows.append(["entity", "\(number)", "missing"])
                continue
            }
            let numbers = SharedEntityNumber.allCases.map { "\(game.number($0, at: entity))" }
            let vectors = SharedEntityVector.allCases.map { "\(game.vector($0, at: entity))" }
            rows.append(["entity", "\(number)", "\(game.entityState(at: entity))"] + numbers + vectors)
        }
        for client in 0..<ServerVariables.clientLimit {
            if let player = try? game.player(client, in: layout) {
                rows.append(["player", "\(client)", "\(game.playerState(at: player))"])
            }
        }
        server.game = consume game
        return rows
    }

    /// Returns an info string without the server's referenced archives.
    ///
    /// Loading the bytecode references `pak8.pk3`, which holds it; the native module loads no file, as id's engine
    /// with a native library doesn't (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameter info: The info string, such as the system information.
    /// - Returns: The info string without `sv_referencedPaks` and `sv_referencedPakNames`.
    static func withoutReferencedPaks(_ info: String) -> String {
        let fields = info.split(separator: "\\", omittingEmptySubsequences: false).dropFirst().map(String.init)
        guard fields.count.isMultiple(of: 2), !fields.isEmpty else { return info }
        return stride(from: 0, to: fields.count, by: 2).filter { !fields[$0].hasPrefix("sv_referencedPak") }
            .map { "\\\(fields[$0])\\\(fields[$0 + 1])" }.joined()
    }
}
