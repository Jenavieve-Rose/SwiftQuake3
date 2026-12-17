// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Making the reachabilities, clusters and file of retail maps again, as id's code does (14.4).
///
/// `retail-reach.tsv` sums up `Reference/aasreach.py`'s capture of id's library on `pak0.pk3` alone, whose area
/// awareness files aren't optimised: each map is loaded with `forcereachability` (the first with `grapplereach`
/// too), run until it is ready, and its lumps and written file summed up; then the first map is loaded again from the file it wrote, with only its
/// clusters made again and the file optimised. Its whole trace is `Reference/captures/retail-reach.txt`.
@Suite("AAS reachability building")
struct AASReachabilityBuildTests {
    @Test(
        "Forced reachabilities, clusters and files on retail maps are id's",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
    func retailMaps() throws {
        var compared: [String] = []
        try Self.replay(maps: Self.comparedMaps()) { step, rows, expected in
            let found =
                step.verb == "loadmap"
                ? rows.filter { $0.first == "map" }.flatMap(\.self) : AASWorldTests.digest(of: rows)
            #expect(found == expected, "\(step)")
            if step.verb == "reachfile", found == expected { compared.append(step.field(0)) }
        }
        #expect(compared.count == Self.comparedMaps().count + 1)
    }

    /// Returns the maps a run compares: the smallest without optimisation, all five in a release build.
    ///
    /// - Returns: The maps' names.
    static func comparedMaps() -> [String] {
        #if DEBUG
            ["q3tourney5"]
        #else
            ["q3tourney5", "q3dm17", "q3dm12", "q3dm19", "q3tourney6"]
        #endif
    }

    /// Replays the summary's steps for some maps in a folder holding `pak0.pk3` alone.
    ///
    /// The steps of other maps are skipped; library variables always run.
    ///
    /// - Parameters:
    ///   - maps: The maps whose steps run.
    ///   - check: Called with each step run, its rows and the summary's fields after the step's own.
    /// - Throws: The decoder's or file system's error.
    private static func replay(
        maps: [String], check: (ReferenceTrace.Step, [[String]], [String]) throws -> Void
    ) throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-reach.tsv", besideTestFile: #filePath)
        let workspace = try TemporaryWorkspace()
        let baseGame = try workspace.makeDirectory("data/\(BaseGame.directoryName)")
        guard let archive = RetailData.archive(named: "pak0.pk3") else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createSymbolicLink(
            at: baseGame.appending(path: "pak0.pk3"), withDestinationURL: archive)
        let folders = GameFolders(
            data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))
        let files = try GameFileSystem(folders: folders)
        let assets = GameAssets(files: files)
        var replay = AASReplay(files: files) { path in try assets.map(at: path) }
        var isInMap = false
        for line in summary {
            let fields = ReferenceTrace.fields(of: line)
            let count = fields.first == "loadmap" ? 2 : fields.count - 3
            guard count > 0,
                let step = ReferenceTrace(
                    lines: [Substring("> " + ReferenceTrace.line(of: Array(fields.prefix(count))))]
                ).steps.first
            else { continue }
            if step.verb == "loadmap" {
                isInMap = maps.contains { step.field(0) == "maps/\($0).bsp" }
            }
            guard isInMap || step.verb == "botvar" else { continue }
            try check(step, try replay.run(step), Array(fields.dropFirst(count)))
        }
    }
}
