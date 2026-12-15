// SPDX-License-Identifier: GPL-2.0-or-later
import CoreGraphics
import Foundation
import ImageIO
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Screenshots (chunk 9.6): the frame is read where the command falls, and the files are id's
/// (`RB_TakeScreenshot`, `R_LevelShot`, `tr_init.c`).
@Suite("Screenshots")
struct ScreenshotTests {
    /// Returns a 2 × 2 capture: red, green on top; blue, white below.
    ///
    /// - Parameter format: The kind of file.
    /// - Returns: The capture.
    private func quarters(_ format: ScreenshotFormat) -> Screenshot {
        Screenshot(
            request: ScreenshotRequest(path: "screenshots/test", format: format), width: 2, height: 2,
            pixels: [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255])
    }

    @Test("A TGA is id's header, then rows bottom first in blue, green, red")
    func targaBytes() throws {
        let file = try quarters(.targa).file(gammaTable: Array(0...255), overbrightBits: 0)
        #expect(Array(file[0..<18]) == [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 2, 0, 24, 0])
        #expect(Array(file[18...]) == [255, 0, 0, 255, 255, 255, 0, 0, 255, 0, 255, 0])
        // The game's own reader gives back the frame.
        let image = try TargaImage(contents: file, file: "test.tga").image
        #expect(image.pixels == quarters(.targa).pixels)
    }

    @Test("The gamma ramp goes into the file only with overbright bits, as R_GammaCorrect")
    func gamma() throws {
        let halving = (0...255).map { UInt8($0 / 2) }
        let plain = try quarters(.targa).file(gammaTable: halving, overbrightBits: 0)
        let corrected = try quarters(.targa).file(gammaTable: halving, overbrightBits: 1)
        #expect(Array(corrected[0..<18]) == Array(plain[0..<18]))
        #expect(Array(corrected[18...]) == plain[18...].map { $0 / 2 })
    }

    @Test("A levelshot is 128 × 128, each texel averaging a 4 × 3 block of the frame scaled to 512 × 384")
    func levelshot() throws {
        // 1024 × 768: the left half red, the right half blue, the bottom row green.
        let width = 1024
        let height = 768
        var pixels: [UInt8] = []
        for row in 0..<height {
            for column in 0..<width {
                pixels +=
                    row == height - 1 ? [0, 255, 0, 255] : column < width / 2 ? [255, 0, 0, 255] : [0, 0, 255, 255]
            }
        }
        let shot = Screenshot(
            request: ScreenshotRequest(path: "levelshots/test.tga", format: .levelshot), width: width, height: height,
            pixels: pixels)
        let file = try shot.file(gammaTable: Array(0...255), overbrightBits: 0)
        #expect(file.count == 18 + 128 * 128 * 3)
        #expect(Array(file[12..<17]) == [128, 0, 128, 0, 24])
        let texel = { (x: Int, y: Int) in Array(file[(18 + (y * 128 + x) * 3)..<(18 + (y * 128 + x) * 3 + 3)]) }
        // TGA rows go bottom first; id's first source row is the frame's bottom, which holds the green line
        // for one of the block's three rows: (0 + 0 + 255 × 4) / 12 = 85 green, (255 × 8) / 12 = 170 red.
        #expect(texel(0, 0) == [0, 85, 170])
        #expect(texel(127, 0) == [170, 85, 0])
        #expect(texel(0, 127) == [0, 0, 255] && texel(127, 127) == [255, 0, 0])
    }

    @Test("A JPEG decodes to the frame's colours")
    func jpeg() throws {
        let pixels = Array(repeating: [200, 40, 90, 255] as [UInt8], count: 64).flatMap(\.self)
        let shot = Screenshot(
            request: ScreenshotRequest(path: "screenshots/test.jpg", format: .jpeg), width: 8, height: 8,
            pixels: pixels)
        let file = try shot.file(gammaTable: Array(0...255), overbrightBits: 0)
        #expect(Array(file.prefix(2)) == [0xFF, 0xD8])
        let source = try #require(CGImageSourceCreateWithData(Data(file) as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 8 && image.height == 8)
    }
}

/// Screenshots on the GPU (chunk 9.6): the read-back sees exactly the passes before the command.
@Suite("Screenshot read-back", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct ScreenshotReadbackTests {
    @Test("A screenshot first in a frame reads the last frame; one after a picture leaves out the open batch")
    func readsWhereItFalls() throws {
        var stack = try FrameStack()
        let whole = RenderCommand.stretchPicture(
            StretchPicture(material: stack.scene.solid, rectangle: [0, 0, 8, 8], textureCoordinates: [0, 0, 1, 1]))
        _ = try stack.draw([.setColour([1, 0, 0, 1]), whole])
        let request = ScreenshotRequest(path: "screenshots/shot0000.tga", format: .targa)
        _ = try stack.draw([.screenshot(request), .setColour([0, 1, 0, 1]), whole])
        let first = try #require(stack.screenshot)
        #expect(first.width == 8 && first.height == 8 && first.request == request)
        #expect(
            stride(from: 0, to: first.pixels.count, by: 4).allSatisfy {
                Array(first.pixels[$0..<($0 + 4)]) == [255, 0, 0, 255]
            })
        // The green picture is still in the open batch when the screenshot is taken, so it isn't in it.
        _ = try stack.draw([.setColour([0, 0, 1, 1]), whole, .screenshot(request)])
        let second = try #require(stack.screenshot)
        #expect(Array(second.pixels[0..<4]) == [0, 255, 0, 255])
        _ = try stack.draw([])
        #expect(stack.screenshot?.width == nil)
    }
}
