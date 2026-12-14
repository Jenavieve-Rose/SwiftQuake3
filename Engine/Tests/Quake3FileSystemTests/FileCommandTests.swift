// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests of the console's side of the files where id's traces don't reach.
@Suite("File commands")
struct FileCommandTests {
    /// Returns a console after the steps of a script, whose first steps make a small game and a mod.
    ///
    /// - Returns: The console, with its files open.
    /// - Throws: What opening the files throws.
    private func makeConsole() throws -> FileReplay {
        let lines = [
            "> pak\tdata/baseq3/pak0.pk3\tdefault.cfg\t=unbindall\tgood.cfg\t=set good 1",
            "> loose\tdata/mod/readme.txt\t=a mod", "> force\tfs_basepath\tdata", "> force\tfs_homepath\thome",
            "> mount",
        ]
        let trace = ReferenceTrace(lines: lines.map { $0[...] })
        var console = try FileReplay(trace)
        for step in trace.steps { _ = console.run(step) }
        return console
    }

    @Test("Scripts run from an archive, and exec adds the extension")
    func runsScript() throws {
        var console = try makeConsole()
        console.addCommandText("exec good\n")
        try console.executeCommandBuffer()
        #expect(console.variables.string("good") == "1")
    }

    @Test("A change of game runs the saved configuration, except in safe mode", arguments: [false, true])
    func changesGame(isSafeMode: Bool) throws {
        var console = try makeConsole()
        try console.variables.set("fs_game", to: "mod")
        let isRestarted = try console.restartFileSystemIfNeeded(checksumFeed: 0, isSafeMode: isSafeMode)
        #expect(isRestarted && console.fileSystem.folders.game == "mod")
        #expect((console.commandBuffer.count == 0) == isSafeMode)
        let isRestartedAgain = try console.restartFileSystemIfNeeded(checksumFeed: 0)
        #expect(!isRestartedAgain)
    }

    @Test("A game that can't run leaves the one before, and fs_game says so")
    func keepsGameAfterFailure() throws {
        var console = try makeConsole()
        try console.variables.set("fs_game", to: "../elsewhere")
        #expect(throws: EngineError.self) { try console.restartFileSystemIfNeeded(checksumFeed: 0) }
        #expect(console.variables.string("fs_game").isEmpty && console.fileSystem.folders.game.isEmpty)
        let isRestarted = try console.restartFileSystemIfNeeded(checksumFeed: 0)
        #expect(!isRestarted)
    }

    @Test("A script in a damaged archive counts as missing, and the damage is reported")
    func reportsDamagedScript() throws {
        let workspace = try TemporaryWorkspace()
        var builder = ZipBuilder()
        builder.add("default.cfg", "unbindall\n")
        builder.add("bad.cfg", "set bad 1\n")
        builder.entries[1].checksum ^= 1
        try workspace.write(builder.data, to: "data/baseq3/pak0.pk3")
        var console = try makeConsole()
        try console.mount(
            GameFolders(data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        #expect(console.readScript(at: "bad.cfg") == nil)
        #expect(console.takePrinted().contains("CRC-32"))
    }
}
