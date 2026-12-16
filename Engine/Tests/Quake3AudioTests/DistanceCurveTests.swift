// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3Audio

/// T12.3: the distance falloff PHASE is given, in both modes, against id's line and ioquake3's OpenAL curve.
///
/// The curves themselves are checked against numbers worked out by hand, and the output against the curves: each
/// frame, the gain it gives a channel's source for the source's distance from the listener.
@Suite("T12.3: distance falloff")
struct DistanceCurveTests {
    /// The largest difference allowed between the gain PHASE holds for a source and the mode's curve.
    static let tolerance = 0.001

    @Test(
        "The gain PHASE holds for a source is the mode's curve within 0.001 at every unit from 0 to 2,000",
        .tags(.audioDevice), arguments: SpatialMode.allCases)
    func sourceGainFollowsCurve(mode: SpatialMode) throws {
        let output = try PHASEAudioOutput(mode: mode)
        defer { output.shutdown() }
        let listener = Vector3(100, -50, 30)
        var worst = (distance: 0.0, difference: 0.0)
        for distance in 0...2000 {
            // A direction that turns with the distance, so the placement on every axis is exercised.
            let angle = Float(distance) * 0.01
            let direction = Vector3(cos(angle), sin(angle), 0.25 * sin(3 * angle))
            var frame = PHASESmokeTests.emptyFrame()
            frame.listenerOrigin = listener
            frame.channelOrigins[0] = listener + direction / simd_length(direction) * Float(distance)
            output.play(frame)
            let difference = abs(output.sourceGain(channel: 0) - mode.gain(atDistance: Double(distance)))
            if difference > worst.difference { worst = (Double(distance), difference) }
        }
        #expect(worst.difference <= Self.tolerance, "\(mode) is \(worst.difference) off at \(worst.distance) units")
    }

    @Test("Classic mode is id's line: full volume to 80 units, then 0.0008 less a unit, silent from 1,330")
    func classicLine() {
        let mode = SpatialMode.classic
        for (distance, gain) in [(0.0, 1.0), (80, 1), (330, 0.8), (580, 0.6), (1330, 0), (1800, 0)] {
            #expect(abs(mode.gain(atDistance: distance) - gain) < 1e-12, "at \(distance)")
        }
    }

    @Test("Spatial mode is OpenAL's clamped inverse distance as ioquake3 set it, faded out from 1,024 to 1,536 units")
    func spatialCurve() {
        let mode = SpatialMode.spatial
        let expected: [(Double, Double)] = [
            (0, 1), (120, 1), (240, 120.0 / 360), (600, 120.0 / 1080), (1024, 120.0 / 1928),
            (1280, 120.0 / 2440 * 0.5), (1536, 0), (2000, 0),
        ]
        for (distance, gain) in expected {
            #expect(abs(mode.gain(atDistance: distance) - gain) < 1e-12, "at \(distance)")
        }
    }

    @Test("A variable names the mode; anything but classic is spatial")
    func variableNames() {
        #expect(SpatialMode(variable: "classic") == .classic)
        #expect(SpatialMode(variable: "spatial") == .spatial)
        #expect(SpatialMode(variable: "") == .spatial)
    }
}
