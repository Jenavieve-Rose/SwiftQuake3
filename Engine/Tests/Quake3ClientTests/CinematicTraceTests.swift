// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// Plays films through the port's client and compares every frame, sample and handle with id's (T13.5).
///
/// `assets-roq.txt` is id's `cl_cin.c` decoding the small films `Reference/roq.py` writes (every kind of chunk and
/// code, packets, the 64 KB chunk that overwrites id's first sound steps, films cut short or not films at all), then
/// playing them as the modules and the console do: on a clock, two at once, looping, holding, drawn, uploaded and
/// stopped (`Reference/id/assets_roq.c`).
@Suite("Cinematic traces", .tags(.parity))
struct CinematicTraceTests {
    @Test("Frames, samples and handles equal id's for the synthetic films")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-roq.txt")
        let replay = try CinematicReplay(trace)
        var frames = 0
        for step in trace.steps {
            let rows = try replay.run(step)
            #expect(rows == CinematicReplay.comparable(step), "\(step)")
            if rows != CinematicReplay.comparable(step) { return }
            frames += rows.count { ["frame", "drawstretchraw", "uploadcinematic"].contains($0.first) }
        }
        // Every kind of film drew: the trace isn't passing for want of rows.
        #expect(frames > 50)
    }
}
