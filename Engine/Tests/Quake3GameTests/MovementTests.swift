// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Runs the port's movement, item rules and trajectories against id's `bg_pmove.c`, `bg_slidemove.c` and
/// `bg_misc.c`, compiled to do their arithmetic as the retail bytecode does (chunk 7.7a).
///
/// The fixtures are summaries: each step with the size and CRC-32 of the rows id's code wrote, so they hold
/// nothing of the game's maps. When one differs, compare with the whole trace that `Scripts/parity.sh` leaves in
/// `Reference/captures/movement.txt` or `retail-movement.txt`.
@Suite("Movement")
struct MovementTests {
    /// The steps of one map, each with what the summary says of its rows.
    struct MapSteps: CustomTestStringConvertible, Sendable {
        /// The steps in order, `loadmap` first, each with its line of the summary.
        var steps: [(step: ReferenceTrace.Step, summary: String)]

        /// The map's path.
        var testDescription: String { steps.first?.step.field(0) ?? "" }
    }

    /// Returns the steps of a summary, grouped by map.
    ///
    /// - Parameter name: The summary's file name.
    /// - Returns: The maps in the order of the summary, and the steps after them; rule steps go with the last.
    /// - Throws: The file system's error when the summary can't be read.
    static func maps(in name: String) throws -> [MapSteps] {
        var maps: [MapSteps] = []
        for line in try ReferenceTrace.lines(ofFixture: name) {
            let isMap = line.hasPrefix("loadmap")
            // A digest is the last three fields of a row, and a map's own row the last seven.
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).dropLast(isMap ? 7 : 3)
            let step = try #require(ReferenceTrace(lines: ["> " + fields.joined(separator: "\t")[...]]).steps.first)
            if isMap || maps.isEmpty { maps.append(MapSteps(steps: [])) }
            maps[maps.count - 1].steps.append((step, String(line)))
        }
        return maps
    }

    /// Returns a step's line of the summary for some rows (`summary` in `Reference/movement.py`).
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - rows: The rows it gave.
    /// - Returns: The line: a map's own row, or the step with how many blocks, their size and their CRC-32.
    static func summary(of step: ReferenceTrace.Step, rows: [[String]]) -> String {
        let name = ([step.verb] + step.fields).joined(separator: "\t")
        let lines = rows.map { $0.joined(separator: "\t") }
        if step.verb == "loadmap" { return ([name] + lines).joined(separator: "\t") }
        var checksum = CRC32()
        var size = 0
        for line in lines {
            let bytes = line.gameBytes + [UInt8(ascii: "\n")]
            checksum.update(with: bytes)
            size += bytes.count
        }
        return "\(name)\t1\t\(size)\t\(checksum.value.eightHexadecimalDigits)"
    }

    /// Runs every step of some maps and compares each with its line of the summary.
    ///
    /// - Parameters:
    ///   - maps: The maps.
    ///   - loadMap: Returns a map by its path.
    /// - Throws: The decoder's error when a map is damaged.
    static func compare(
        _ maps: [MapSteps], loading loadMap: @escaping @Sendable (String) throws -> BSPFile
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for map in maps {
                group.addTask {
                    var replay = MovementReplay(loadMap: loadMap)
                    for (step, summary) in map.steps {
                        let rows = try replay.run(step)
                        #expect(Self.summary(of: step, rows: rows) == summary, "\(step)")
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    @Test("Every mode in the test room, and the item rules and trajectories, give id's rows to the last bit")
    func matchesRoom() async throws {
        let neighbour = #filePath.replacingOccurrences(of: "Quake3GameTests", with: "Quake3CollisionTests")
        let trace = try ReferenceTrace(named: "collision.txt", besideTestFile: neighbour)
        let room = try TestMaps.file("maps/room.bsp", in: trace)
        let maps = try Self.maps(in: "movement.tsv")
        #expect(maps.flatMap(\.steps).count(where: { $0.step.verb == "movement" }) == 28)
        try await Self.compare(maps) { _ in room }
    }
}

/// Runs the port's movement on every map of id's nine archives against id's own code (chunk 7.7a).
@Suite("Retail movement", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailMovementTests {
    @Test("A walk from three spawn points on every map, and every mode on three, give id's rows to the last bit")
    func matchesReference() async throws {
        let workspace = try TemporaryWorkspace()
        let assets = GameAssets(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        let maps = try MovementTests.maps(in: "retail-movement.tsv")
        #expect(maps.count == 36)
        try await MovementTests.compare(maps) { path in try assets.map(at: path) }
    }
}
