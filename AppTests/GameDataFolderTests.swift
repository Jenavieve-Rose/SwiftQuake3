// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Testing

@testable import SwiftQuake3

/// Tests of how the launcher classifies a picked folder and remembers it.
///
/// They cover `GameDataFolder` and `GameDataSelection`. Each test builds its own installation of empty
/// archives in the temporary directory, so none needs the player's data.
@Suite("GameDataFolder")
struct GameDataFolderTests {
    @Test("An installation folder that contains a complete baseq3 is ready")
    func acceptsTheInstallationFolder() throws {
        let installation = try makeInstallation(archives: BaseGame.idArchiveNames)
        defer { try? FileManager.default.removeItem(at: installation) }

        let expectedBaseGame = installation.appending(path: "baseq3", directoryHint: .isDirectory)
        #expect(GameDataFolder.evaluate(installation) == .ready(baseGame: expectedBaseGame))
    }

    @Test("Picking baseq3 itself is accepted too")
    func acceptsTheBaseGameFolder() throws {
        let installation = try makeInstallation(archives: BaseGame.idArchiveNames)
        defer { try? FileManager.default.removeItem(at: installation) }
        let baseGame = installation.appending(path: "baseq3", directoryHint: .isDirectory)

        #expect(GameDataFolder.evaluate(baseGame) == .ready(baseGame: baseGame))
    }

    @Test("A folder without all nine id archives names the ones that are missing")
    func reportsMissingArchives() throws {
        let installation = try makeInstallation(archives: ["pak0.pk3", "pak1.pk3"])
        defer { try? FileManager.default.removeItem(at: installation) }

        let missing = (2...8).map { "pak\($0).pk3" }
        #expect(GameDataFolder.evaluate(installation) == .incomplete(folder: installation, missingArchives: missing))
    }

    @MainActor
    @Test("The chosen folder is remembered for the next launch")
    func remembersTheChoice() throws {
        let installation = try makeInstallation(archives: BaseGame.idArchiveNames)
        defer { try? FileManager.default.removeItem(at: installation) }
        let suiteName = "swiftquake3-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(GameDataSelection(defaults: defaults).folder == .notChosen)
        GameDataSelection(defaults: defaults).choose(installation)

        guard case .ready = GameDataSelection(defaults: defaults).folder else {
            Issue.record("A new launch should find the remembered folder ready.")
            return
        }
    }

    /// Creates an installation folder whose `baseq3` holds empty archives, and returns the folder.
    ///
    /// The folder has a unique name in the temporary directory. The caller removes it.
    ///
    /// - Parameter archives: The file names to create in `baseq3`, such as `pak0.pk3`.
    /// - Returns: The installation folder, the one that contains `baseq3`.
    /// - Throws: The file system's error when a directory or file cannot be created.
    private func makeInstallation(archives: [String]) throws -> URL {
        let installation = FileManager.default.temporaryDirectory
            .appending(path: "swiftquake3-\(UUID().uuidString)", directoryHint: .isDirectory)
        let baseGame = installation.appending(path: "baseq3", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: baseGame, withIntermediateDirectories: true)
        for name in archives {
            try Data().write(to: baseGame.appending(path: name))
        }
        return installation
    }
}
