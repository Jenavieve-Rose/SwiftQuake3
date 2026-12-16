// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's `RB_DeformTessGeometry` and `RB_SurfaceEntity` through the port's Swift reference of the
/// vertex deforms (chunk 11.7, design doc D-19) and its effect surfaces (chunk 11.2).
///
/// The materials, in `Reference/id/scripts/assets-deforms.script`, hold every kind of deform alone (every wave
/// table, a wave of frequency 0, a division by zero, a noise wave that stops the game) and chained, sprites
/// before and after vertex deforms, and more deforms than id keeps. They run over three quads at three times,
/// seen from the world, from a turned entity, from a scaled entity in a mirror and from a tilted view. Then
/// sprites, rail cores, rail rings and lightning bolts of every length, short and none included, are made from
/// four views, two of them mirrored, with id's rail cvars and others.
@Suite("Deform trace", .tags(.parity))
struct DeformTraceTests {
    @Test("Every deformed or generated point, normal, coordinate and triangle is id's, bit for bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-deforms.txt")
        var replay = try DeformReplay(trace)
        for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step), "\(step)") }
    }
}
