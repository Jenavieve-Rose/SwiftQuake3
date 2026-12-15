// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Replays id's client captures through the port's client, with the bytecode cgame and the native one (T8.3,
/// T8.5 to T8.7).
@Suite("Client against id's", .tags(.parity))
struct ClientTraceTests {
    @Test(
        "Keys, mouse and joystick make id's commands and packets, over the loopback and the internet (T8.3)",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func inputMatchesReference() throws {
        try Self.replay("client-input.txt", keepsCalls: false)
    }

    @Test(
        "four.dm_68 plays to id's render calls, sounds, snapshots and commands (T8.5)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func demoMatchesReference() throws {
        try Self.replay("retail-demo.txt")
    }

    @Test(
        "A timedemo of four.dm_68 reads a message a frame and counts id's frames (T8.6)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func timeDemoMatchesReference() throws {
        try Self.replay("retail-timedemo.txt")
    }

    @Test(
        "Lost, truncated, oversized and garbled demos end as id's do (T8.2, T8.6)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func damagedDemosMatchReference() throws {
        try Self.replay("retail-damaged-demos.txt", damagedDemos: true)
    }

    @Test(
        "The native cgame plays four.dm_68 to the bytecode's render and sound calls, normally and timed (T8.7)",
        .tags(.retailData), .enabled(if: RetailData.isAvailable), arguments: ["retail-demo.txt", "retail-timedemo.txt"])
    func nativeClientGameMatchesBytecode(_ name: String) throws {
        try Self.replay(name, isNativeClientGame: true)
    }

    @Test(
        "The native cgame predicts a connected player to the bytecode's render and sound calls (T8.7, 8.8b)",
        .tags(.retailData),
        .disabled("Needs Phase 13: a local game, the port's server and client over the loopback (13.1, ledger L-4)"))
    func nativePredictionMatchesBytecode() throws {
        // A demo never predicts: `CG_PredictPlayerState` only interpolates during playback. This test plays one
        // scripted session on `q3dm1` through Phase 13's host with each cgame and compares the two call streams.
        Issue.record("Written with Phase 13's host, which runs a server and a client together")
    }

    /// Plays a capture through a fresh client and checks every step's rows.
    ///
    /// - Parameters:
    ///   - name: The capture's file name in the fixtures.
    ///   - keepsCalls: Whether the capture summarises the renderer's and sound system's calls.
    ///   - damagedDemos: Whether the damaged copies of `four.dm_68` are saved first, as the harness saves them.
    ///   - isNativeClientGame: Whether the client runs the native cgame in place of the bytecode.
    /// - Throws: `EngineError` when the client stops, and other errors when the capture or the data is missing.
    static func replay(
        _ name: String, keepsCalls: Bool = true, damagedDemos: Bool = false, isNativeClientGame: Bool = false
    ) throws {
        let workspace = try TemporaryWorkspace()
        let folders = try workspace.linkRetailArchives()
        let files = try GameFileSystem(folders: folders)
        if damagedDemos {
            let original = try #require(try files.contents(of: DamagedDemo.originalPath))
            for (demoName, bytes) in DamagedDemo.copies(of: original) {
                #expect(files.save(bytes, to: "demos/\(demoName)"))
            }
        }
        let replay = try ClientReplay(files: files, keepsCalls: keepsCalls, isNativeClientGame: isNativeClientGame)
        for step in try ReferenceTrace(named: name).steps {
            let rows = try replay.run(step)
            #expect(rows == step.rows, "\(step): \(firstDifference(rows, step.rows))")
            if rows != step.rows { break }
        }
    }

    /// Returns where two lists of rows first differ, for a failure message.
    ///
    /// - Parameters:
    ///   - rows: The port's rows.
    ///   - expected: id's rows.
    /// - Returns: The first different row of each, or the first extra row.
    static func firstDifference(_ rows: [[String]], _ expected: [[String]]) -> String {
        guard let index = rows.indices.first(where: { $0 < expected.count && rows[$0] != expected[$0] }) else {
            return "port has \(rows.count) rows, id \(expected.count): \(rows.dropFirst(expected.count).first ?? []) "
                + "\(expected.dropFirst(rows.count).first ?? [])"
        }
        return "row \(index): port \(rows[index]), id \(expected[index])"
    }
}
