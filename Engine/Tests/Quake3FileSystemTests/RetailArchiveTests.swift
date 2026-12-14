// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests that read the player's own archives (T2.6 and T2.7).
@Suite("Retail archives", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct RetailArchiveTests {
    /// The number of files in each of id's archives, without folders (design doc, section 3.3).
    private static let fileCounts = [3357, 23, 128, 3, 256, 3, 50, 3, 5]

    /// The folder that holds the test's links and saved files.
    private let workspace: TemporaryWorkspace

    /// Creates the test's folder.
    ///
    /// - Throws: The file system's error when the folder can't be made.
    init() throws { workspace = try TemporaryWorkspace() }

    /// Returns the folders of a game with only id's nine archives, as links to the player's own.
    ///
    /// - Returns: The folders.
    /// - Throws: The file system's error when a link can't be made.
    private func linkedFolders() throws -> GameFolders {
        let baseGame = try workspace.makeDirectory("data/\(BaseGame.directoryName)")
        for name in BaseGame.idArchiveNames {
            try FileManager.default.createSymbolicLink(
                at: baseGame.appending(path: name), withDestinationURL: try #require(RetailData.archive(named: name)))
        }
        return GameFolders(
            data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))
    }

    @Test("All nine have id's checksums and the known number of files")
    func haveKnownContents() throws {
        let archives = try BaseGame.idArchiveNames.map { name in
            try ZipArchive(at: try #require(RetailData.archive(named: name)), name: name)
        }
        #expect(archives.map(\.checksum) == BaseGame.idArchiveChecksums)
        #expect(archives.map { $0.entries.count { $0.size > 0 } } == Self.fileCounts)
    }

    @Test("They mount in id's order, give their files, and nothing in the player's folder changes")
    func mount() throws {
        let playerFolder = try #require(RetailData.directory)
        let before = try TemporaryWorkspace.snapshot(of: playerFolder)
        let files = try GameFileSystem(folders: try linkedFolders())

        let checksums = BaseGame.idArchiveChecksums.reversed().map { "\(Int32(bitPattern: $0)) " }.joined()
        #expect(files.archiveChecksums == checksums)
        #expect(files.archiveNames == "pak8 pak7 pak6 pak5 pak4 pak3 pak2 pak1 pak0")
        #expect(Set(files.listFiles(in: "maps", extension: ".bsp")).isSuperset(of: ["q3dm0.bsp", "q3tourney6.bsp"]))
        let script = String(gameBytes: try #require(try files.contents(of: "default.cfg")))
        #expect(script.contains("unbindall"))
        #expect(try files.contents(of: "maps/q3dm1.bsp")?.prefix(4).elementsEqual("IBSP".utf8) == true)
        // pak8 has 1.32's game module, which proves that the newest archive wins.
        #expect(files.pureChecksum(ofArchiveWith: "vm/cgame.qvm") != nil)
        _ = try files.contents(of: "vm/qagame.qvm")
        #expect(files.serverGameChecksum == "977125798")

        files.save([1], to: "q3config.cfg")
        #expect(try TemporaryWorkspace.snapshot(of: playerFolder) == before)
    }

    @Test("Every file of the eight patch archives is whole")
    func patchArchivesAreWhole() throws {
        for name in BaseGame.idArchiveNames.dropFirst() {
            let archive = try ZipArchive(at: try #require(RetailData.archive(named: name)), name: name)
            for entry in archive.entries { #expect(try archive.contents(of: entry).count == entry.size) }
        }
    }
}
