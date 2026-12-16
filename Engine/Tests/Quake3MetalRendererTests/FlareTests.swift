// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// 11.6's flares on the GPU, under Metal validation (doc D-17).
///
/// `q3dm0`'s lamps are drawn with `r_flares 1`, each tested against the frame's depth by a visibility query whose
/// answer the next frame uses.
@Suite(
    "Flares on the GPU", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct FlareTests {
    /// The viewpoint: a corridor of lamps, some behind pillars.
    static let view = WorldViewCapture.View(
        name: "flares", origin: Vector3(500, -330, 40), angles: Vector3(-15, 90, 0), pixels: [])

    @Test("A flare is drawn from the frame after its first test, and only where its test passed")
    func fadesInFromTheNextFrame() throws {
        let probe = try WorldViewProbe(map: "maps/q3dm0.bsp", width: 640, height: 480)
        let fieldOfView = SIMD2<Float>(90, 73.739792)
        let plain = try probe.draw(Self.view, fieldOfView: fieldOfView, time: 9_700)
        let plainLast = try probe.draw(Self.view, fieldOfView: fieldOfView, time: 10_000)
        probe.scene.worldSettings.drawsFlares = true
        var frames: [[UInt8]] = []
        var speeds: [BackEndSpeeds] = []
        for time in [9_700, 9_800, 10_000] as [Int32] {
            frames.append(try probe.draw(Self.view, fieldOfView: fieldOfView, time: time))
            speeds.append(probe.scene.planner?.speeds ?? BackEndSpeeds())
        }
        try MainMenuCapture.save(frames[2], width: 640, height: 480, as: "flares-port.tga")
        // The first frame has no answers yet, so it draws no flare.
        #expect(speeds[0].flareTests > 0)
        #expect(speeds[0].flareRenders == 0)
        #expect(frames[0] == plain)
        // The third frame faded in what the second frame's tests found.
        let answers = probe.scene.planner?.flares.lastResults ?? [:]
        let seen = answers.values.count { $0 }
        #expect(seen > 0 && seen < answers.count, "seen \(seen) of \(answers.count)")
        #expect(speeds[2].flareRenders == seen)
        let brighter = stride(from: 0, to: plainLast.count, by: 4).count { pixel in
            (0..<3).contains { frames[2][pixel + $0] > plainLast[pixel + $0] }
        }
        #expect(brighter > 1_000, "pixels a flare brightened: \(brighter)")
        #expect(probe.scene.planner?.pendingFlareTests == speeds[2].flareTests)
    }
}
