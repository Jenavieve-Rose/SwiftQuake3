// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's `tr_sky.c` through the port's ``SkyMaths`` (T11.3).
///
/// The triangles, in `Reference/id/scripts/assets-sky.script`, are a cube around the viewer, large and small
/// triangles all round, edges on and within `ON_EPSILON` of the clip planes, and one triangle below, from four
/// views with different far distances. Each is drawn with a sky that has a far box, one with two cloud stages, one
/// with both, and one whose box images are missing; then the cloud tables of each height are written.
@Suite("Sky trace", .tags(.parity))
struct SkyTraceTests {
    @Test("Sky clipping, the far box's strips and the clouds' points and coordinates are id's, bit for bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-sky.txt")
        var replay = try SkyReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step), "\(step)") }
    }
}
