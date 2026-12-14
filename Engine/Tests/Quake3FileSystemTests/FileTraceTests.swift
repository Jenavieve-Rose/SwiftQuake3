// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the traces of id's own `files.c` and `unzip.c` through the port (T2.1, T2.5 and the handles of 2.7).
@Suite("File system traces", .tags(.parity))
struct FileTraceTests {
    @Test("Every step gives id's rows", arguments: ["files-search", "files-pure", "files-handles"])
    func matchesReference(name: String) throws {
        let trace = try ReferenceTrace(named: "\(name).txt")
        var replay = try FileReplay(trace)
        #expect(trace.steps.count > 50)
        for step in trace.steps { #expect(replay.run(step) == step.rows, "\(step)") }
    }
}
