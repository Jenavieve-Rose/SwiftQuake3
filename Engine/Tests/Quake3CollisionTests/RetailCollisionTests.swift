// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Runs collision on every map of id's nine archives against id's own code (T4.3 and T4.6).
///
/// `retail-collision.tsv` has each step with the size and the CRC-32 of the rows id's code gave, so it holds
/// nothing of the maps. When one differs, compare with the whole trace, which `Scripts/parity.sh` leaves in
/// `Reference/captures/retail-collision.txt`.
@Suite("Retail collision", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailCollisionTests {
    /// The steps of one map, each with what the summary says of its rows.
    struct MapSteps: CustomTestStringConvertible, Sendable {
        /// The steps in order, `loadmap` first, each with its line of the summary.
        var steps: [(step: ReferenceTrace.Step, summary: String)]

        /// The map's path.
        var testDescription: String { steps.first?.step.field(0) ?? "" }
    }

    /// The maps that have 10,000 traces each of a box and a capsule (T4.3).
    private static let tracedMaps = ["maps/q3dm1.bsp", "maps/q3dm6.bsp", "maps/q3dm17.bsp"]

    /// Returns the steps of every map.
    ///
    /// - Returns: The maps in the order of the summary.
    /// - Throws: The file system's error when the summary can't be read.
    private static func maps() throws -> [MapSteps] {
        var maps: [MapSteps] = []
        for line in try ReferenceTrace.lines(ofFixture: "retail-collision.tsv") {
            let isMap = line.hasPrefix("loadmap")
            // A digest is the last three fields of a row, and a map's own row the last seven.
            let fields = line.split(separator: "\t").dropLast(isMap ? 7 : 3)
            let step = try #require(ReferenceTrace(lines: ["> " + fields.joined(separator: "\t")[...]]).steps.first)
            if isMap { maps.append(MapSteps(steps: [])) }
            maps[maps.count - 1].steps.append((step, String(line)))
        }
        return maps
    }

    /// Returns a step's line of the summary for some rows.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - rows: The rows it gave.
    /// - Returns: The line.
    private static func summary(of step: ReferenceTrace.Step, rows: [[String]]) -> String {
        let name = ([step.verb] + step.fields).joined(separator: "\t")
        let lines = rows.map { $0.joined(separator: "\t") }
        if step.verb == "loadmap" { return ([name] + lines).joined(separator: "\t") }
        var checksum = CRC32()
        var size = 0
        for line in lines {
            let bytes = Array(line.utf8) + [UInt8(ascii: "\n")]
            checksum.update(with: bytes)
            size += bytes.count
        }
        return "\(name)\t1\t\(size)\t\(checksum.value.eightHexadecimalDigits)"
    }

    /// Returns the maps that this run compares.
    ///
    /// Without optimisation all of them take minutes, so only one is done. `Scripts/verify.sh` runs the rest in a
    /// release build.
    ///
    /// - Returns: The maps.
    /// - Throws: The file system's error when the summary can't be read.
    private static func comparedMaps() throws -> [MapSteps] {
        let maps = try maps()
        #expect(maps.count == 36)
        #if DEBUG
            return maps.filter { $0.testDescription == "maps/q3dm17.bsp" }
        #else
            return maps
        #endif
    }

    @Test("Every map's checksum, curves, visibility, contents and traces are id's, to the last bit")
    func matchesReference() async throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        let maps = try Self.comparedMaps()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for map in maps {
                group.addTask {
                    var replay = CollisionReplay { path in try assets.map(at: path) }
                    for (step, summary) in map.steps {
                        let rows = try replay.run(step)
                        #expect(Self.summary(of: step, rows: rows) == summary, "\(map.testDescription)")
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    @Test("Three maps have 10,000 traces of a box and 10,000 of a capsule", arguments: tracedMaps)
    func traceCounts(path: String) throws {
        let map = try #require(try Self.maps().first { $0.testDescription == path })
        for shape in ["box", "capsule"] {
            let steps = map.steps.map(\.step).filter { $0.verb == "traces" && $0.fields.suffix(2) == [shape, "world"] }
            #expect(steps.map { $0.number(1) }.reduce(0, +) == 10000)
        }
    }
}
