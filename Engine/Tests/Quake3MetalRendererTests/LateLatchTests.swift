// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// Late latching (`r_lateLatch`): turning a frame's view as it goes to the GPU draws what turning the view angles
/// would have drawn.
@Suite("Late latching")
struct LateLatchTests {
    @Test("A latched yaw and pitch give the transform of the view with those angles added")
    func turnMatchesAngles() {
        let projection = Calibration.projectionMatrix(fieldOfViewX: 90, fieldOfViewY: 73.74, zNear: 4, zFar: 4096)
        let origin = Vector3(120, -340, 64)
        let start = Angles(pitch: 20, yaw: 135, roll: 0)
        let axis = Axis(start)
        var model = matrix_identity_float4x4
        model.columns.3 = SIMD4(8, 16, 4, 1)
        let view = Calibration.viewMatrix(origin: origin, axis: axis)
        let latch = LatchedView(
            view: 0, basis: ViewLatch.Basis(taken: .zero, yawPerCount: 0, pitchPerCount: 0), projection: projection,
            origin: origin, axis: axis, transforms: [1])
        let other = matrix_identity_float4x4
        let turned = latch.turned([other, projection * view * model], by: SIMD2(3, -2))
        let expected =
            projection
            * Calibration.viewMatrix(origin: origin, axis: Axis(Angles(pitch: 18, yaw: 138, roll: 0))) * model
        #expect(turned[0] == other)
        for column in 0..<4 {
            let difference = simd_abs(turned[1][column] - expected[column])
            #expect(difference.max() < 1e-3, Comment(rawValue: "column \(column)"))
        }
        #expect(latch.turned([other], by: .zero) == [other])
    }

    @Test(
        "On q3dm1 a frame latched 3 degrees round looks like the frame drawn 3 degrees round",
        .tags(.retailData, .gpu),
        .enabled(if: RetailData.isAvailable && GPUSupport.device != nil, "Needs retail data and a Metal 4 GPU"))
    func samePicture() throws {
        let probe = try WorldViewProbe(width: 320, height: 240)
        // A floor spot of the map, found among the casters cg_shadows 5 keeps.
        probe.scene.worldSettings.shadows = 5
        _ = probe.scene.beginRegistration()
        try probe.scene.loadWorld("maps/q3dm1.bsp")
        probe.scene.endRegistration()
        let spot = try #require(try ClosedShadowTests.spots(probe).first)
        probe.scene.worldSettings.shadows = 0
        let view = WorldViewCapture.View(
            name: "late-latch", origin: spot + Vector3(0, 0, 48), angles: Vector3(10, 200, 0), pixels: [])
        let turnedView = WorldViewCapture.View(
            name: "late-latch-turned", origin: view.origin, angles: Vector3(8, 203, 0), pixels: [])
        let field = ClosedShadowTests.fieldOfView
        let still = try probe.draw(view, fieldOfView: field, time: 10_000)
        let drawnTurned = try probe.draw(turnedView, fieldOfView: field, time: 10_000)
        let latch = ViewLatch()
        probe.scene.viewLatch = latch
        probe.scene.worldSettings.latchesView = true
        latch.setRates(yaw: 0.1, pitch: -0.1)
        latch.markTaken()
        latch.addPointer(horizontal: 30, vertical: 20)
        let latched = try probe.draw(view, fieldOfView: field, time: 10_000)
        #expect(latched != still)
        var close = 0
        for pixel in stride(from: 0, to: latched.count, by: 4) {
            let difference = (0..<3).map { abs(Int(latched[pixel + $0]) - Int(drawnTurned[pixel + $0])) }.max() ?? 0
            if difference <= 8 { close += 1 }
        }
        let share = Double(close) / Double(latched.count / 4)
        #expect(share > 0.99, "\(share) of the pixels within 8/255")
    }
}
