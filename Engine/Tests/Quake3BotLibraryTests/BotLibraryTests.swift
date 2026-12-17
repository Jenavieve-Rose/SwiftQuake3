// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests of the bot library's face (`be_interface.c`).
struct BotLibraryTests {
    /// Returns a library over an empty game.
    ///
    /// - Parameter workspace: The folder to make the game in.
    /// - Returns: The library, not set up.
    /// - Throws: The file system's error.
    private func makeLibrary(in workspace: TemporaryWorkspace) throws -> BotLibrary {
        _ = try workspace.makeBaseGame(inFolder: "data", archives: ["pak0.pk3"])
        let folders = GameFolders(
            data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))
        return BotLibrary(files: try GameFileSystem(folders: folders))
    }

    @Test("BLERR_ codes have id's numbers")
    func statusNumbers() {
        #expect(BotLibraryStatus.allCases.map(\.rawValue) == Array(0...12))
    }

    @Test("Variables are set before setup and read back cut to the buffer")
    func variables() throws {
        var library = try makeLibrary(in: TemporaryWorkspace())
        #expect(library.setVariable("MaxClients", to: "64") == .noError)
        #expect(library.variable("maxclients", capacity: 64) == "64")
        #expect(library.variable("maxclients", capacity: 2) == "6")
        #expect(library.variable("maxclients", capacity: 0) == "")
        #expect(library.variable("nothing", capacity: 64) == "")
    }

    @Test("Calls before setup print id's error and answer BLERR_LIBRARYNOTSETUP")
    func beforeSetup() throws {
        var library = try makeLibrary(in: TemporaryWorkspace())
        let world = RecordingBotImport()
        #expect(try library.shutDown(world: world) == .libraryNotSetUp)
        #expect(try library.startFrame(time: 1, world: world) == .libraryNotSetUp)
        #expect(try library.loadMap("q3dm1", world: world) == .libraryNotSetUp)
        #expect(library.updateEntity(3, state: nil, world: world) == .libraryNotSetUp)
        #expect(
            world.prints.map(\.text) == [
                "BotLibShutdown: bot library used before being setup\n",
                "BotStartFrame: bot library used before being setup\n",
                "BotLoadMap: bot library used before being setup\n",
                "BotUpdateEntity: bot library used before being setup\n",
            ])
        #expect(world.prints.allSatisfy { $0.kind == .error })
        #expect(!library.isNavigationInitialized && library.test() == 0)
    }

    @Test("Setup reads its limits, prints id's banner, and stops at the first part that fails")
    func setUp() throws {
        var library = try makeLibrary(in: TemporaryWorkspace())
        let world = RecordingBotImport()
        library.setVariable("maxclients", to: "64")
        #expect(try library.setUp(world: world) == .cannotLoadWeaponConfiguration)
        #expect(
            world.prints.map(\.text) == [
                "------- BotLib Initialization -------\n", "counldn't load weapons.c\n",
                "couldn't load the weapon config\n",
            ])
        #expect(library.maximumClients == 64 && library.maximumEntities == 1024 && !library.isSetUp)
    }
}
