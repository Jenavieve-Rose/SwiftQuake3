// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Frames planned on the render thread (`r_smp 1`, owner's call 18 Dec 2026) against frames planned on the
/// client's actor.
@Suite(
    "Planning on the render thread", .tags(.retailData, .gpu),
    .enabled(if: RetailData.isAvailable && GPUSupport.device != nil, "Needs retail data and a Metal 4 GPU"))
struct PipelinedPlanningTests {
    @Test("Planned on the render thread, q3dm1 with a shadowed model draws the frames planned on the client's actor")
    func sameFrames() throws {
        let probe = try ClosedShadowTests.probe()
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        for spot in try ClosedShadowTests.spots(probe).prefix(3) {
            let entities = [ModelShadowTests.legs(model: model, standingOn: spot)]
            var frames: [[UInt8]] = []
            for isPipelined in [false, true, true] {
                probe.scene.isPipelined = isPipelined
                frames.append(
                    try probe.draw(
                        ModelShadowTests.view(above: spot), fieldOfView: ClosedShadowTests.fieldOfView,
                        time: 10_000, entities: entities))
                #expect(probe.scene.planner != nil, "the planner is back after the sync")
            }
            #expect(frames[1] == frames[0], "spot \(spot)")
            #expect(frames[2] == frames[0], "spot \(spot), a second pipelined frame")
        }
        probe.scene.isPipelined = false
    }

    @Test("A model registered while a frame is planned on the render thread reaches the planner")
    func registrationWaits() throws {
        let probe = try ClosedShadowTests.probe()
        probe.scene.isPipelined = true
        let spot = try #require(try ClosedShadowTests.spots(probe).first)
        _ = try probe.draw(
            ModelShadowTests.view(above: spot), fieldOfView: ClosedShadowTests.fieldOfView, time: 10_000)
        probe.scene.beginFrame(stereoFrame: 0)
        probe.scene.endFrame()
        #expect(probe.scene.isBackEndBusy)
        let model = probe.scene.registerModel("models/players/sarge/lower.md3")
        #expect(!probe.scene.isBackEndBusy)
        #expect(probe.scene.planner?.models.count == probe.scene.models.count)
        let frame = try probe.draw(
            ModelShadowTests.view(above: spot), fieldOfView: ClosedShadowTests.fieldOfView, time: 10_000,
            entities: [ModelShadowTests.legs(model: model, standingOn: spot)])
        probe.scene.isPipelined = false
        let reference = try probe.draw(
            ModelShadowTests.view(above: spot), fieldOfView: ClosedShadowTests.fieldOfView, time: 10_000,
            entities: [ModelShadowTests.legs(model: model, standingOn: spot)])
        #expect(frame == reference)
    }
}
