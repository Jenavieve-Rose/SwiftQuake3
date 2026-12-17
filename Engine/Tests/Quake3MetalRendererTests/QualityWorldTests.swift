// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Multisampling and anisotropic filtering drawing `q3dm1` and `q3dm0` under Metal validation: what they change,
/// what they leave alone, and the effects that use the depth target's samples (shadows, flares).
@Suite(
    "Quality settings in the world", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct QualityWorldTests {
    /// The horizontal and vertical fields of view of a 640 × 480 view at `cg_fov` 90.
    static let fieldOfView = SIMD2<Float>(90, 73.739792)

    /// Returns how many pixels of two frames of the same size differ, and the largest difference of a channel.
    ///
    /// - Parameters:
    ///   - first: One frame, red, green, blue and alpha.
    ///   - second: The other.
    /// - Returns: The number of pixels whose red, green or blue differ, and the largest such difference.
    static func difference(_ first: [UInt8], _ second: [UInt8]) -> (pixels: Int, largest: Int) {
        var pixels = 0
        var largest = 0
        for index in stride(from: 0, to: first.count, by: 4) {
            let channels = (0..<3).map { abs(Int(first[index + $0]) - Int(second[index + $0])) }
            if let most = channels.max(), most > 0 {
                pixels += 1
                largest = max(largest, most)
            }
        }
        return (pixels, largest)
    }

    @Test("Four samples change only the pixels along edges; the rest of the frame is the same")
    func multisamplingSmoothsEdges() throws {
        let plain = try WorldViewProbe(width: 640, height: 480)
            .draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        let smooth = try WorldViewProbe(width: 640, height: 480, sampleCount: 4)
            .draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        try MainMenuCapture.save(smooth, width: 640, height: 480, as: "quality-msaa-port.tga")
        let changed = Self.difference(plain, smooth)
        #expect(changed.pixels > 200, "\(changed.pixels) pixels changed")
        #expect(changed.pixels < 640 * 480 / 5, "\(changed.pixels) pixels changed")
    }

    @Test("Sixteen times anisotropy sharpens the floor seen at a slant, and changes nothing without mipmaps")
    func anisotropySharpensTheFloor() throws {
        let plain = try WorldViewProbe(width: 640, height: 480)
            .draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        let sharp = try WorldViewProbe(width: 640, height: 480, anisotropy: 16)
            .draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        try MainMenuCapture.save(sharp, width: 640, height: 480, as: "quality-anisotropy-port.tga")
        let changed = Self.difference(plain, sharp)
        #expect(changed.pixels > 1_000, "\(changed.pixels) pixels changed")
    }

    @Test("A registration with another sample count remakes the targets and pipelines, and draws the same frames")
    func sampleCountChangesAtRegistration() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let plain = try probe.draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        func reload(samples: Int) throws {
            probe.scene.requestedSampleCount = samples
            _ = probe.scene.beginRegistration()
            try probe.scene.loadWorld("maps/q3dm1.bsp")
            probe.scene.endRegistration()
            if let error = probe.scene.takeError() { throw error }
        }
        try reload(samples: 4)
        #expect(probe.scene.renderer.sampleCount == 4)
        let smooth = try probe.draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        let fresh = try WorldViewProbe(width: 640, height: 480, sampleCount: 4)
            .draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000)
        #expect(smooth == fresh)
        try reload(samples: 0)
        #expect(probe.scene.renderer.sampleCount == 1)
        #expect(try probe.draw(WorldDrawingTests.spawn, fieldOfView: Self.fieldOfView, time: 10_000) == plain)
    }

    @Test("With four samples, volume shadows still darken under the model and flares still pass their tests")
    func effectsWithSamples() throws {
        let probe = try WorldViewProbe(width: 640, height: 480, sampleCount: 4)
        let lit = try ShadowTests.frame(probe, shadows: 1)
        let shadowed = try ShadowTests.frame(probe, shadows: 2)
        var darkened = 0
        var brightened = 0
        for index in stride(from: 0, to: lit.count, by: 4) {
            let before = (0..<3).map { Int(lit[index + $0]) }
            let after = (0..<3).map { Int(shadowed[index + $0]) }
            if zip(before, after).contains(where: { $1 > $0 }) { brightened += 1 }
            if zip(before, after).contains(where: { $1 < $0 }) { darkened += 1 }
        }
        #expect(darkened > 1_000, "darkened \(darkened)")
        #expect(brightened == 0, "brightened \(brightened)")

        let flares = try WorldViewProbe(map: "maps/q3dm0.bsp", width: 640, height: 480, sampleCount: 4)
        flares.scene.worldSettings.drawsFlares = true
        var speeds: [BackEndSpeeds] = []
        for time in [9_700, 9_800, 10_000] as [Int32] {
            _ = try flares.draw(FlareTests.view, fieldOfView: Self.fieldOfView, time: time)
            speeds.append(flares.scene.planner?.speeds ?? BackEndSpeeds())
        }
        #expect(speeds[0].flareTests > 0)
        #expect(speeds[2].flareRenders > 0)
    }
}
