// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.3: routing gives id's travel times, next steps, predictions, alternative goals and cache counts.
///
/// `bots-routing.txt` is id's `be_aas_route.c` and `be_aas_routealt.c`, and the run-time parts of `be_aas_reach.c`
/// and `be_aas_sample.c`, on `Reference/aas.py`'s room (`Reference/aasroute.py`): every verb of
/// `Reference/id/bots_routing.c`, then again after the file loads anew. `retail-routing.tsv` sums up id's code on
/// three retail maps chosen for their clusters and portals, 5,000 seeded route queries each with the other verbs, a
/// row for each step with the digest of what it wrote; its whole trace is `Reference/captures/retail-routing.txt`,
/// for finding a difference. Both captures give the caches room enough that none is freed, so the counts of the
/// floods are id's; ``boundedCachesRouteAlike()`` shows that the port's bound changes no route.
@Suite("Area awareness routing")
struct AASRoutingTests {
    @Test("The made-up room routes as id's code does")
    func syntheticRoom() throws {
        let trace = try ReferenceTrace(named: "bots-routing.txt")
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(String(step.field(1).dropFirst()).gameBytes), to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        let assets = GameAssets(files: files)
        var replay = AASReplay(files: files) { path in try assets.map(at: path) }
        for step in trace.steps where !["force", "loose", "mount"].contains(step.verb) {
            let rows = try replay.run(step)
            #expect(rows == step.rows, "\(step)")
            if rows != step.rows { return }
        }
    }

    @Test(
        "5,000 route queries on each retail map are id's",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable),
        arguments: Self.comparedMaps())
    func retailMap(_ name: String) throws {
        var compared = 0
        try Self.replayRetail(name) { step, rows, expected in
            let found =
                step.verb == "loadmap"
                ? rows.filter { $0.first == "map" }.flatMap(\.self) : AASWorldTests.digest(of: rows)
            #expect(found == expected, "\(step)")
            if step.verb == "routes", step.number(1) == 5000 { compared += step.number(1) }
        }
        #expect(compared == 5000)
    }

    @Test(
        "Caches bounded to 128 kilobytes give the same routes",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func boundedCachesRouteAlike() throws {
        var routes: [[[String]]] = []
        var statistics: [[[String]]] = []
        for bound in [1 << 20, 128] {
            var found: [[String]] = []
            var counts: [[String]] = []
            try Self.replayRetail("q3dm1", cacheKilobytes: bound, only: ["routes", "routestats"]) { step, rows, _ in
                if step.verb == "routes" { found += rows.filter { $0.first == "route" } }
                if step.verb == "routestats" { counts += rows }
            }
            routes.append(found)
            statistics.append(counts)
        }
        #expect(routes[0].count == 6000)
        #expect(routes[0] == routes[1])
        // The caches held differ only when the bound freed some.
        #expect(statistics[0] != statistics[1])
    }

    /// The verbs that load a map and make its routing, which a replay of some verbs alone still runs.
    static let preparingVerbs: Set<String> = ["botvar", "loadmap", "aassetup", "aasload", "routeframe", "aasshutdown"]

    /// Returns the retail maps a run compares: one without optimisation, all three in a release build.
    ///
    /// - Returns: The maps' names.
    static func comparedMaps() -> [String] {
        #if DEBUG
            ["q3dm1"]
        #else
            ["q3dm7", "q3dm1", "q3dm11"]
        #endif
    }

    /// Replays the steps of `retail-routing.tsv` that belong to one map, and the library variables before them.
    ///
    /// - Parameters:
    ///   - name: The map's name.
    ///   - cacheKilobytes: The bound put on the routing caches in place of the capture's, or `nil` for the
    ///     capture's.
    ///   - verbs: The verbs of `Reference/id/bots_routing.c` to run, or `nil` for every verb; loads, frames and
    ///     library variables always run.
    ///   - check: Called with each step run, its rows and the summary's fields after the step's own.
    /// - Throws: The decoder's or file system's error.
    private static func replayRetail(
        _ name: String, cacheKilobytes: Int? = nil, only verbs: Set<String>? = nil,
        check: (ReferenceTrace.Step, [[String]], [String]) throws -> Void
    ) throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-routing.tsv", besideTestFile: #filePath)
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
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
            if step.verb == "loadmap" { isInMap = step.field(0) == "maps/\(name).bsp" }
            guard isInMap || step.verb == "botvar" else { continue }
            if let verbs, !verbs.contains(step.verb), !Self.preparingVerbs.contains(step.verb) { continue }
            if let cacheKilobytes, step.verb == "routeframe" {
                replay.variables.set("max_routingcache", to: String(cacheKilobytes))
            }
            try check(step, try replay.run(step), Array(fields.dropFirst(count)))
        }
    }
}
