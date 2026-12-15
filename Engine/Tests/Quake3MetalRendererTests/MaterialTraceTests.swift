// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's `tr_shader.c` finishing shaders through the port's material registry (T9.3).
@Suite("Material trace", .tags(.parity))
struct MaterialTraceTests {
    @Test("Every finished material, handle, remapping and drawing order is id's")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-shaders.txt")
        var replay = try MaterialReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step), "\(step)") }
    }
}
