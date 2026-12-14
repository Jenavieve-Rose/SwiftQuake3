// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Tests of the base game's archive names and the search for missing ones.
///
/// The last test reads the player's own data and is skipped when there is none; the others need no data.
@Suite("BaseGame")
struct BaseGameTests {
    @Test("The id archives are pak0.pk3 through pak8.pk3")
    func namesTheNineIDArchives() {
        #expect(BaseGame.idArchiveNames.count == 9)
        #expect(BaseGame.idArchiveNames.first == "pak0.pk3")
        #expect(BaseGame.idArchiveNames.last == "pak8.pk3")
    }

    @Test("An empty folder is missing every id archive")
    func reportsEveryArchiveMissingFromAnEmptyFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "swiftquake3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(BaseGame.missingIDArchives(in: folder) == BaseGame.idArchiveNames)
    }

    @Test(
        "The player's own base game is complete",
        .tags(.retailData),
        .enabled(if: RetailData.isAvailable)
    )
    func retailBaseGameIsComplete() throws {
        let directory = try #require(RetailData.directory)
        #expect(BaseGame.missingIDArchives(in: directory).isEmpty)
    }
}
