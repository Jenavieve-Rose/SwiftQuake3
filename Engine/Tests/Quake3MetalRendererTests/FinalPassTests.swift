// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// T10.6: the final pass shows every level of the frame through id's display ramp, within 1/255.
///
/// 1.32b gave the display a hardware ramp (`R_SetColorMappings`, `tr_image.c`): each level raised to `1 / r_gamma`,
/// shifted left by the overbright bits and held at 255. The port draws the frame through that ramp in its last pass.
/// The test clears frames to every level, in each channel at once, and reads the surface back.
@Suite(
    "T10.6: the final pass's gamma and overbright", .tags(.gpu),
    .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct FinalPassTests {
    /// Returns the level id's ramp shows for `level`, worked out as `R_SetColorMappings` did.
    ///
    /// - Parameters:
    ///   - level: The frame's level, 0 to 255.
    ///   - gamma: `r_gamma`.
    ///   - overbrightBits: The overbright bits in use.
    /// - Returns: The shown level.
    static func idRamp(_ level: Int, gamma: Float, overbrightBits: Int) -> Int {
        var shown = level
        if gamma != 1 { shown = Int(255 * pow(Double(Float(level) / 255), Double(1 / gamma)) + 0.5) }
        return min(max(shown << overbrightBits, 0), 255)
    }

    @Test(
        "Every level comes out as id's ramp shows it",
        arguments: [(Float(1), 0), (1, 1), (1.3, 0), (1.6, 1), (0.7, 1), (2.5, 2)])
    func rampMatchesId(gamma: Float, overbrightBits: Int) throws {
        var settings = TextureSettings()
        settings.gamma = gamma
        settings.overBrightBits = overbrightBits
        settings.isFullscreen = true
        settings.deviceSupportsGamma = true
        let mappings = ColorMappings(settings: settings)
        #expect(mappings.overbrightBits == overbrightBits)
        let device = try #require(GPUSupport.device)
        let surface = try OffscreenSurface(device: device, size: PixelSize(width: 4, height: 4))
        let renderer = try MetalRenderer(device: device, surface: surface)
        renderer.displayRamp = mappings.gammaTable
        var worst = 0
        for level in stride(from: 0, to: 256, by: 3) {
            // Red, green and blue take three neighbouring levels.
            let levels = [level, min(level + 1, 255), min(level + 2, 255)]
            try renderer.drawFrame(
                clearingTo: SIMD4(Float(levels[0]) / 255, Float(levels[1]) / 255, Float(levels[2]) / 255, 1))
            try renderer.waitUntilIdle()
            let pixel = Array(surface.readPixels().prefix(4))
            // The surface is blue, green, red, alpha.
            let shown = [Int(pixel[2]), Int(pixel[1]), Int(pixel[0])]
            for channel in 0..<3 {
                let expected = Self.idRamp(levels[channel], gamma: gamma, overbrightBits: overbrightBits)
                #expect(Int(mappings.gammaTable[levels[channel]]) == expected)
                worst = max(worst, abs(shown[channel] - expected))
            }
        }
        #expect(worst <= 1, "the largest difference was \(worst)/255")
    }

    @Test("Without a device ramp the frame is shown as it is")
    func identityWithoutDeviceRamp() throws {
        let device = try #require(GPUSupport.device)
        let surface = try OffscreenSurface(device: device, size: PixelSize(width: 4, height: 4))
        let renderer = try MetalRenderer(device: device, surface: surface)
        try renderer.drawFrame(clearingTo: SIMD4(Float(37) / 255, Float(128) / 255, Float(250) / 255, 1))
        try renderer.waitUntilIdle()
        #expect(Array(surface.readPixels().prefix(3)) == [250, 128, 37])
    }
}
