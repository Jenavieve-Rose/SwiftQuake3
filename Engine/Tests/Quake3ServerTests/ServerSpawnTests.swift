// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Spawns retail maps with the retail game module, and compares the level with id's server's (T7.4).
@Suite("Server spawn", .tags(.parity))
struct ServerSpawnTests {
    @Test(
        "Four retail maps spawn with id's configstrings, baselines, variables, time and game output",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailMapsMatchReference() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var replay = SpawnReplay(files: files)
        let trace = try ReferenceTrace(named: "retail-server.txt")
        var spawnCount = 0
        for step in trace.steps {
            let rows = try replay.run(step)
            let expected = step.rows
            #expect(Self.gameLines(rows) == Self.gameLines(expected), "\(step)")
            #expect(rows.filter { $0.first != "line" } == expected.filter { $0.first != "line" }, "\(step)")
            if step.verb == "spawn" { spawnCount += 1 }
        }
        #expect(spawnCount == 4)
    }

    /// Returns the lines that the game module printed, leaving out what id's engine and the port print
    /// differently.
    ///
    /// The game prints from the start of a spawn up to the server's heading, as the last level shuts down, and
    /// from its own heading to the end. The engine's lines between them, which list files and memory, differ.
    ///
    /// - Parameter rows: A step's rows.
    /// - Returns: The `line` rows that the game printed, in order.
    static func gameLines(_ rows: [[String]]) -> [[String]] {
        let lines = rows.filter { $0.first == "line" }
        let serverHeading = ["line"] + SpawnReplay.textFields("------ Server Initialization ------")
        let gameHeading = ["line"] + SpawnReplay.textFields("------- Game Initialization -------")
        guard let server = lines.firstIndex(of: serverHeading), let game = lines.firstIndex(of: gameHeading) else {
            return lines
        }
        return Array(lines[..<server] + lines[game...])
    }
}
