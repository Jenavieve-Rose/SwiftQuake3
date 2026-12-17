// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Multisampling and anisotropic filtering (`r_ext_multisample`, `r_ext_texture_filter_anisotropic`,
/// `r_ext_max_anisotropy`), additions to 1.32b that the app turns on by default (owner's call, 17 December 2026).
///
/// Every frame here is drawn under Metal validation, as every renderer test is.
@Suite(
    "Quality settings", .tags(.gpu), .serialized,
    .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct QualitySettingsTests {
    /// Returns a picture of a material over a rectangle, the whole image.
    ///
    /// - Parameters:
    ///   - material: The material.
    ///   - rectangle: The left, top, width and height in pixels.
    /// - Returns: The command.
    private func picture(_ material: MaterialHandle, _ rectangle: SIMD4<Float>) -> RenderCommand {
        .stretchPicture(StretchPicture(material: material, rectangle: rectangle, textureCoordinates: [0, 0, 1, 1]))
    }

    @Test("The samples asked for are lowered to the most the device draws with, and 0 or 1 is none")
    func supportedCounts() throws {
        let stack = try FrameStack()
        let renderer = stack.renderer
        #expect(renderer.supportedSampleCount(0) == 1)
        #expect(renderer.supportedSampleCount(1) == 1)
        #expect(renderer.supportedSampleCount(2) == 2)
        #expect(renderer.supportedSampleCount(3) == 2)
        #expect(renderer.supportedSampleCount(4) == 4, "every Apple GPU draws with 4 samples")
        #expect(renderer.supportedSampleCount(64) >= 4)
        #expect(renderer.sampleCount == 1)
    }

    @Test("With 4 samples, pictures cover their rectangles, blend over the last frame, and a screenshot reads it")
    func multisampledPictures() throws {
        var stack = try FrameStack(sampleCount: 4)
        #expect(stack.renderer.sampleCount == 4)
        #expect(stack.renderer.targets.samples?.sampleCount == 4)
        #expect(stack.renderer.targets.depth.sampleCount == 4)
        let first = try stack.draw([.setColour([0, 0, 1, 1]), picture(stack.scene.solid, [0, 0, 8, 8])])
        #expect(first.allSatisfy { $0 == [0, 0, 255, 255] })
        let pixels = try stack.draw([.setColour([1, 0, 0, 0.5]), picture(stack.scene.other, [0, 0, 8, 4])])
        // Alpha 0.5 is the byte 127: red 127/255 over the kept samples' blue × 128/255.
        for (index, pixel) in pixels.enumerated() {
            let isBlended = index < FrameStack.side * 4
            let expected: [Int] = isBlended ? [127, 0, 128, 255] : [0, 0, 255, 255]
            let channels = [pixel.x, pixel.y, pixel.z, pixel.w].map(Int.init)
            #expect(zip(channels, expected).allSatisfy { abs($0 - $1) <= 1 }, "pixel \(index): \(pixel)")
        }
        // A screenshot first in a frame reads the last frame, resolved from its samples.
        _ = try stack.draw([.screenshot(ScreenshotRequest(path: "screenshots/quality", format: .targa))])
        let shot = try #require(stack.screenshot)
        // The frame keeps the blend's alpha, which the screen shows opaque, so only the colours are compared.
        let shown = pixels.flatMap { [$0.x, $0.y, $0.z] }
        let read = stride(from: 0, to: shot.pixels.count, by: 4).flatMap { shot.pixels[$0..<($0 + 3)] }
        #expect(read == shown)
    }

    @Test("Anisotropy is set on mipmapped samplers only, held between 1 and 16")
    func anisotropicSamplers() {
        let mipmapped = TextureSamplers.descriptor(
            mode: .linearMipmapLinear, wrap: .repeat, hasWhiteBorder: false, maximumAnisotropy: 16)
        #expect(mipmapped.maxAnisotropy == 16)
        let flat = TextureSamplers.descriptor(mode: nil, wrap: .clamp, hasWhiteBorder: false, maximumAnisotropy: 16)
        #expect(flat.maxAnisotropy == 1)
        #expect(TextureSamplers.descriptor(mode: .nearest, wrap: .repeat, hasWhiteBorder: false).maxAnisotropy == 1)
    }
}
