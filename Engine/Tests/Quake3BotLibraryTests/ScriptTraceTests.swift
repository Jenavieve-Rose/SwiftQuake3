// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T14.1: the script reader, precompiler, structure reader and library variables give id's tokens, values and
/// messages (`l_script.c`, `l_precomp.c`, `l_struct.c`, `l_libvar.c`).
///
/// The four `bots-*.txt` fixtures are id's code on scripts written for the purpose (`Reference/id/scripts`):
/// every kind of token, escapes and flags; every directive, macros, `#` and `##`, expressions, includes and the
/// built-in defines; a structure with a field of every kind; source handles and global defines; and the library's
/// variables. `retail-bot-scripts.tsv` sums up id's precompiler on every bot script of the retail archives, a row
/// for each file with the digest of what it wrote; its whole trace is `Reference/captures/retail-bot-scripts.txt`.
@Suite("Bot scripts")
struct ScriptTraceTests {
    @Test(
        "Made-up scripts read as id's code reads them",
        arguments: ["bots-script.txt", "bots-precompiler.txt", "bots-structures.txt", "bots-handles.txt"])
    func syntheticScripts(_ fixture: String) throws {
        let trace = try ReferenceTrace(named: fixture)
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(String(step.field(1).dropFirst()).gameBytes), to: step.field(0))
        }
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        var replay = ScriptReplay(files: files)
        var differences = 0
        for step in trace.steps where !["force", "loose", "mount"].contains(step.verb) {
            let rows = replay.run(step)
            #expect(rows == step.rows, "line \(step.line): \(step.verb) \(step.fields.prefix(2))")
            if rows != step.rows { differences += 1 }
            if differences >= 5 { return }
        }
    }

    @Test(
        "Every retail bot script reads as id's code reads it",
        .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
    func retailScripts() throws {
        let summary = try ReferenceTrace.lines(ofFixture: "retail-bot-scripts.tsv")
        let workspace = try TemporaryWorkspace()
        var replay = ScriptReplay(files: try GameFileSystem(folders: try workspace.linkRetailArchives()))
        var compared = 0
        for line in summary {
            let fields = ReferenceTrace.fields(of: line)
            guard fields.count > 3 else { continue }
            let text = ReferenceTrace.line(of: Array(fields.dropLast(3)))
            guard let step = ReferenceTrace(lines: [Substring("> " + text)]).steps.first else { continue }
            #expect(Self.digest(of: replay.run(step)) == Array(fields.suffix(3)), "\(text)")
            compared += 1
        }
        #expect(compared == summary.count)
    }

    /// Returns the digest the summary keeps of a step's rows, what was printed included (`digest_row`,
    /// `Reference/idcapture.py`).
    ///
    /// - Parameter rows: The rows.
    /// - Returns: The number of rows, the size in bytes of their lines, each followed by a line feed, and their
    ///   CRC-32.
    static func digest(of rows: [[String]]) -> [String] {
        let text = rows.flatMap { (ReferenceTrace.line(of: $0) + "\n").gameBytes }
        var checksum = CRC32()
        checksum.update(with: text)
        return [String(rows.count), String(text.count), checksum.value.eightHexadecimalDigits]
    }
}
