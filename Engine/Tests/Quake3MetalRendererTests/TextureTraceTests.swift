// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's `tr_image.c` through the port's texture registry (T9.2).
@Suite("Texture trace", .tags(.parity))
struct TextureTraceTests {
    @Test("Every level, filter and image is what id gave OpenGL")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-textures.txt")
        var replay = try TextureReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == TextureReplay.comparable(step), "\(step)") }
    }
}
