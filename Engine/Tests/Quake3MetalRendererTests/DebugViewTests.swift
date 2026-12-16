// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// 11.7's debug views, `r_showtris` and `r_shownormals` (`DrawTris`, `DrawNormals`), on `q3dm1` under Metal
/// validation.
@Suite(
    "Debug views", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct DebugViewTests {
    /// Returns how many of a frame's pixels are pure white.
    ///
    /// - Parameter pixels: The frame, red, green, blue and alpha.
    /// - Returns: The count.
    static func whitePixels(_ pixels: [UInt8]) -> Int {
        stride(from: 0, to: pixels.count, by: 4).count { pixel in (0..<3).allSatisfy { pixels[pixel + $0] == 255 } }
    }

    @Test("Triangles are outlined and normals drawn in white over the view, and nothing else changes colour")
    func drawsOverTheView() throws {
        let probe = try WorldViewProbe(width: 640, height: 480)
        let view = WorldViewCapture.View(
            name: "debug", origin: Vector3(216, 1328, 70), angles: Vector3(20, 0, 0), pixels: [])
        let fieldOfView = SIMD2<Float>(90, 73.739792)
        let plain = try probe.draw(view, fieldOfView: fieldOfView, time: 10_000)
        probe.scene.worldSettings.showsTriangles = true
        let triangles = try probe.draw(view, fieldOfView: fieldOfView, time: 10_000)
        probe.scene.worldSettings.showsTriangles = false
        probe.scene.worldSettings.showsNormals = true
        let normals = try probe.draw(view, fieldOfView: fieldOfView, time: 10_000)
        try MainMenuCapture.save(triangles, width: 640, height: 480, as: "showtris-port.tga")
        try MainMenuCapture.save(normals, width: 640, height: 480, as: "shownormals-port.tga")
        let base = Self.whitePixels(plain)
        #expect(Self.whitePixels(triangles) > base + 10_000, "outlined: \(Self.whitePixels(triangles))")
        #expect(Self.whitePixels(normals) > base + 100, "normals: \(Self.whitePixels(normals))")
        // Only white is added: every changed pixel became white.
        for frame in [triangles, normals] {
            let changed = stride(from: 0, to: plain.count, by: 4).filter { pixel in
                (0..<3).contains { frame[pixel + $0] != plain[pixel + $0] }
            }
            #expect(changed.allSatisfy { pixel in (0..<3).allSatisfy { frame[pixel + $0] == 255 } })
        }
    }
}
