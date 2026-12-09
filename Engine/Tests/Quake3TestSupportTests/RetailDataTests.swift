// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Design doc tests T0.2 and T0.3.
@Suite("RetailData")
struct RetailDataTests {
    @Test("A folder above the start that holds all nine id archives is found")
    func findsDataBesideTheProject() throws {
        let workspace = try TemporaryWorkspace()
        let baseGame = try workspace.makeBaseGame(inFolder: "Game3", archives: BaseGame.idArchiveNames)
        let start = try workspace.makeDirectory("SwiftQuake3/Engine/Tests")

        let found = RetailData.locateDirectory(environment: [:], searchingUpwardFrom: start)

        #expect(found?.standardizedFileURL == baseGame.standardizedFileURL)
    }

    @Test("A base game with an id archive missing is not accepted")
    func rejectsIncompleteData() throws {
        let workspace = try TemporaryWorkspace()
        try workspace.makeBaseGame(inFolder: "Game3", archives: Array(BaseGame.idArchiveNames.dropLast()))
        let start = try workspace.makeDirectory("SwiftQuake3")

        #expect(RetailData.locateDirectory(environment: [:], searchingUpwardFrom: start) == nil)
    }

    @Test("The environment override wins, and a bad override finds nothing")
    func honoursTheEnvironmentOverride() throws {
        let workspace = try TemporaryWorkspace()
        try workspace.makeBaseGame(inFolder: "Game3", archives: BaseGame.idArchiveNames)
        let elsewhere = try workspace.makeBaseGame(inFolder: "Elsewhere", archives: BaseGame.idArchiveNames)
        let start = try workspace.makeDirectory("SwiftQuake3")

        let overridden = RetailData.locateDirectory(
            environment: [RetailData.environmentKey: elsewhere.path(percentEncoded: false)],
            searchingUpwardFrom: start
        )
        let missing = RetailData.locateDirectory(
            environment: [RetailData.environmentKey: workspace.root.appending(path: "nowhere").path],
            searchingUpwardFrom: start
        )

        #expect(overridden?.standardizedFileURL == elsewhere.standardizedFileURL)
        #expect(missing == nil)
    }

    @Test(
        "A pak0.pk3 that fails id's pak checksum is rejected",
        .disabled("Needs Phase 2: the PK3 reader and the MD4 pak checksum (design doc ledger L-1)")
    )
    func rejectsAModifiedBaseArchive() {
        Issue.record("Re-enable at the Phase 2 gate.")
    }
}

/// A throwaway directory tree for one test, removed when the test ends.
private final class TemporaryWorkspace {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "swiftquake3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func makeDirectory(_ relativePath: String) throws -> URL {
        let directory = root.appending(path: relativePath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Creates `<folder>/baseq3` holding empty files with the given archive names.
    @discardableResult
    func makeBaseGame(inFolder folder: String, archives: [String]) throws -> URL {
        let baseGame = try makeDirectory("\(folder)/\(BaseGame.directoryName)")
        for name in archives {
            try Data().write(to: baseGame.appending(path: name))
        }
        return baseGame
    }
}
