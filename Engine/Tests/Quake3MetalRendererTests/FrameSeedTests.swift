// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// When a run of passes may leave out the frame seed: only when its first pass begins a view that clears the colour
/// of the whole screen, which then overwrites every sample.
@Suite("Frame seed")
struct FrameSeedTests {
    /// The size of the targets in the rules' cases.
    static let size = PixelSize(width: 640, height: 480)

    @Test("A run that starts with a full-screen view clearing its colour needs no seed")
    func fullScreenClear() {
        let views = [PlannedView(viewport: [0, 0, 640, 480], clearsColour: true, firstDraw: 3)]
        let run = PassRun(draws: 3..<10, views: 0..<1, isFirst: true, isLast: true)
        #expect(!FrameSeed.isNeeded(for: run, views: views, size: Self.size))
    }

    @Test("A run needs the seed when its view keeps the colour, is smaller than the screen, or starts after a pass")
    func seedKept() {
        let run = PassRun(draws: 3..<10, views: 0..<1, isFirst: true, isLast: true)
        for view in [
            PlannedView(viewport: [0, 0, 640, 480], clearsColour: false, firstDraw: 3),
            PlannedView(viewport: [0, 0, 320, 480], clearsColour: true, firstDraw: 3),
            PlannedView(viewport: [0, 10, 640, 470], clearsColour: true, firstDraw: 3),
            PlannedView(viewport: [0, 0, 640, 480], clearsColour: true, firstDraw: 4),
        ] {
            #expect(FrameSeed.isNeeded(for: run, views: [view], size: Self.size), "\(view)")
        }
        let twoDimensional = PassRun(draws: 0..<4, views: 0..<0, isFirst: true, isLast: true)
        #expect(FrameSeed.isNeeded(for: twoDimensional, views: [], size: Self.size))
        let empty = PassRun(draws: 3..<3, views: 0..<1, isFirst: true, isLast: true)
        let clearing = [PlannedView(viewport: [0, 0, 640, 480], clearsColour: true, firstDraw: 3)]
        #expect(FrameSeed.isNeeded(for: empty, views: clearing, size: Self.size))
    }

    @Test(
        "With r_fastsky and 4 samples, a frame without the seed is the same after any earlier frame",
        .tags(.retailData, .gpu),
        .enabled(if: RetailData.isAvailable && GPUSupport.device != nil, "Needs retail data and a Metal 4 GPU"))
    func samePictures() throws {
        let probe = try WorldViewProbe(width: 320, height: 240, sampleCount: 4)
        // The floor spots come from the casters that cg_shadows 5 keeps.
        probe.scene.worldSettings.shadows = 5
        _ = probe.scene.beginRegistration()
        try probe.scene.loadWorld("maps/q3dm1.bsp")
        probe.scene.endRegistration()
        let spots = try ClosedShadowTests.spots(probe)
        let first = ModelShadowTests.view(above: try #require(spots.first))
        let second = ModelShadowTests.view(above: try #require(spots.last))
        let field = ClosedShadowTests.fieldOfView
        _ = try probe.draw(first, fieldOfView: field, time: 10_000)
        let afterOther = try probe.draw(second, fieldOfView: field, time: 10_000)
        let afterSame = try probe.draw(second, fieldOfView: field, time: 10_000)
        #expect(afterOther == afterSame)
    }
}
