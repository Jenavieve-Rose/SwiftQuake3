// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3TestSupport
import Testing

/// Plays a match of three bots with the retail game module, and compares it with id's server's (T14.6).
///
/// `Reference/bots_match.py` has id's server, with the whole bot library, run the retail `qagame.qvm` on `q3dm1` with
/// three bots for 2,000 frames of 50 milliseconds. ``BotMatchReplay`` plays the same steps here.
@Suite("Bot match", .tags(.parity))
struct BotMatchTests {
    /// The furthest an entity or a client may be from where id's server has it, in each axis: 1/8 of a unit.
    static let positionTolerance: Float = 0.125

    @Test(
        "Three bots play q3dm1 for 2,000 frames to id's positions within 1/8 unit and id's scores",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailMatchMatchesReference() async throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var replay = BotMatchReplay(files: files)
        let trace = try ReferenceTrace(named: "retail-bot-match.txt")
        for step in trace.steps {
            let rows = try await replay.run(step)
            if step.verb == "matchframes" {
                Self.compareMatch(rows, with: step.rows)
            } else if step.verb == "spawn" {
                #expect(ServerSpawnTests.gameLines(rows) == ServerSpawnTests.gameLines(step.rows), "\(step)")
                #expect(rows.filter { $0.first != "line" } == step.rows.filter { $0.first != "line" }, "\(step)")
            } else {
                #expect(rows == step.rows, "\(step)")
            }
        }
    }

    /// Compares the match's rows with id's, recording the first difference of each kind.
    ///
    /// Frames must come at id's times; entities and clients must be where id's are, within
    /// ``positionTolerance``, with id's other fields; scores must be id's. The frames' checksums and the text rows
    /// are left out of the criterion, though on 16 Dec 2026 they matched id's byte for byte too.
    ///
    /// - Parameters:
    ///   - rows: The rows the replay wrote.
    ///   - expected: id's rows.
    static func compareMatch(_ rows: [[String]], with expected: [[String]]) {
        for kind in ["frame", "entity", "client", "score"] {
            let ours = rows.filter { $0.first == kind }
            let theirs = expected.filter { $0.first == kind }
            #expect(ours.count == theirs.count, "\(kind) rows")
            for (index, pair) in zip(ours, theirs).enumerated() where !matches(pair.0, pair.1) {
                Issue.record("\(kind) row \(index) differs: \(pair.0) against id's \(pair.1)")
                break
            }
        }
    }

    /// Returns `true` if a row matches id's: frames by number and time, scores exactly, and entities and clients
    /// with their vectors within ``positionTolerance`` and their other fields equal; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - row: The replay's row.
    ///   - reference: id's row.
    /// - Returns: Whether the two match.
    static func matches(_ row: [String], _ reference: [String]) -> Bool {
        guard row.count == reference.count else { return false }
        switch row.first {
        case "frame": return row[1...2] == reference[1...2]
        case "entity", "client":
            return zip(row, reference).allSatisfy { field, expected in
                guard field.contains(" ") else { return field == expected }
                return zip(floats(field), floats(expected)).allSatisfy { abs($0 - $1) <= positionTolerance }
            }
        default: return row == reference
        }
    }

    /// Returns the floats of a vector field: three floats' bits in hexadecimal, separated by spaces.
    ///
    /// - Parameter field: The field, such as `43540000 45138000 42600000`.
    /// - Returns: The floats; a word that isn't hexadecimal reads as not-a-number, so it never matches.
    static func floats(_ field: String) -> [Float] {
        field.split(separator: " ").map { UInt32($0, radix: 16).map(Float.init(bitPattern:)) ?? .nan }
    }
}
