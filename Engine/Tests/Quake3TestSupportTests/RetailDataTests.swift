// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Tests of the search for the player's retail data (design doc tests T0.2 and T0.3).
///
/// Each test lays out its own folders in a ``TemporaryWorkspace``, so none needs the real data.
@Suite("RetailData")
struct RetailDataTests {
    @Test("A folder above the start that holds all nine id archives is found")
    func findsDataBesideTheProject() throws {
        let workspace = try TemporaryWorkspace()
        let baseGame = try workspace.makeBaseGame(inFolder: "Game3", archives: BaseGame.idArchiveNames)
        let start = try workspace.makeDirectory("SwiftQuake3/Engine/Tests")

        let found = RetailData.locateDirectory(
            environment: [:], searchingUpwardFrom: start, expecting: try Self.checksum(in: baseGame))

        #expect(found?.standardizedFileURL == baseGame.standardizedFileURL)
    }

    @Test("A base game with an id archive missing is not accepted")
    func rejectsIncompleteData() throws {
        let workspace = try TemporaryWorkspace()
        let archives = Array(BaseGame.idArchiveNames.dropLast())
        let baseGame = try workspace.makeBaseGame(inFolder: "Game3", archives: archives)
        let start = try workspace.makeDirectory("SwiftQuake3")
        let checksum = try Self.checksum(in: baseGame)

        #expect(
            RetailData.locateDirectory(environment: [:], searchingUpwardFrom: start, expecting: checksum) == nil)
    }

    @Test("The environment override wins, and a bad override finds nothing")
    func honoursTheEnvironmentOverride() throws {
        let workspace = try TemporaryWorkspace()
        try workspace.makeBaseGame(inFolder: "Game3", archives: BaseGame.idArchiveNames)
        let elsewhere = try workspace.makeBaseGame(inFolder: "Elsewhere", archives: BaseGame.idArchiveNames)
        let start = try workspace.makeDirectory("SwiftQuake3")
        let checksum = try Self.checksum(in: elsewhere)

        let overridden = RetailData.locateDirectory(
            environment: [RetailData.environmentKey: elsewhere.path(percentEncoded: false)],
            searchingUpwardFrom: start,
            expecting: checksum
        )
        let missing = RetailData.locateDirectory(
            environment: [RetailData.environmentKey: workspace.root.appending(path: "nowhere").path],
            searchingUpwardFrom: start,
            expecting: checksum
        )

        #expect(overridden?.standardizedFileURL == elsewhere.standardizedFileURL)
        #expect(missing == nil)
    }

    @Test("A pak0.pk3 that fails id's pak checksum is rejected")
    func rejectsAModifiedBaseArchive() throws {
        let workspace = try TemporaryWorkspace()
        let baseGame = try workspace.makeBaseGame(inFolder: "Game3", archives: BaseGame.idArchiveNames)
        let start = try workspace.makeDirectory("SwiftQuake3")
        let genuine = try Self.checksum(in: baseGame)
        var modified = ZipBuilder()
        modified.add("default.cfg", "bind x quit\n")

        #expect(RetailData.locateDirectory(environment: [:], searchingUpwardFrom: start) == nil)
        #expect(
            RetailData.locateDirectory(environment: [:], searchingUpwardFrom: start, expecting: genuine) != nil)
        for contents in [modified.data, Data(), Data("no archive".utf8)] {
            try contents.write(to: baseGame.appending(path: "pak0.pk3"))
            #expect(
                RetailData.locateDirectory(environment: [:], searchingUpwardFrom: start, expecting: genuine) == nil)
        }
    }

    /// Returns the checksum of a base game's first archive.
    ///
    /// - Parameter baseGame: The `baseq3` folder.
    /// - Returns: The checksum.
    /// - Throws: `MalformedDataError` when the archive can't be read.
    private static func checksum(in baseGame: URL) throws -> UInt32 {
        try ZipArchive(at: baseGame.appending(path: "pak0.pk3"), name: "pak0.pk3").checksum
    }
}
