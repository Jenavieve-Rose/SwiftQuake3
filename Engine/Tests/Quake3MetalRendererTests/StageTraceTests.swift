// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's `tr_shade_calc.c` through the port's Swift reference of the stage maths (T9.4).
@Suite("Stage trace", .tags(.parity))
struct StageTraceTests {
    @Test("Every colour, alpha and texture coordinate is id's, bit for bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-stages.txt")
        var replay = try StageReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step), "\(step)") }
    }
}
