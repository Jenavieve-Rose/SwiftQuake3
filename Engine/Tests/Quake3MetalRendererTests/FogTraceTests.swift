// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's fog maths through the port's ``FogVectors`` and ``FogMaths`` (T11.4).
///
/// The script, `Reference/id/scripts/assets-fog.script`, makes four fog volumes (a level surface, none, a tilted
/// surface, and a thin one whose depth is clamped), puts points in and out of them and just either side of each
/// surface, and looks from five views, inside and outside, in the world and on four entities. For each it writes
/// the fog pass's colours, coordinates and densities, and every stage of five materials faded as `ComputeColors`
/// fades them.
@Suite("Fog trace", .tags(.parity))
struct FogTraceTests {
    @Test("Fog coordinates, densities and faded colours are id's, bit for bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-fog.txt")
        var replay = try FogReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step), "\(step)") }
    }
}
