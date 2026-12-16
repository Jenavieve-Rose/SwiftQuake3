// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// 2D frames drawn on the GPU (chunk 9.6): pictures land on the right pixels, in the right colours, blended as
/// their materials say.
@Suite("Frame drawing", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct FrameDrawTests {
    /// The surface's width and height in pixels.
    static let side = FrameStack.side

    /// Returns a picture of a material over a rectangle, the whole image.
    ///
    /// - Parameters:
    ///   - material: The material.
    ///   - rectangle: The left, top, width and height in pixels.
    /// - Returns: The command.
    private func picture(_ material: MaterialHandle, _ rectangle: SIMD4<Float>) -> RenderCommand {
        .stretchPicture(StretchPicture(material: material, rectangle: rectangle, textureCoordinates: [0, 0, 1, 1]))
    }

    @Test("A coloured picture covers exactly its rectangle; the first frame starts black")
    func pictureCoversRectangle() throws {
        var stack = try FrameStack()
        let pixels = try stack.draw([.setColour([1, 0, 0, 1]), picture(stack.scene.solid, [2, 1, 4, 3])])
        for y in 0..<Self.side {
            for x in 0..<Self.side {
                let inside = (2..<6).contains(x) && (1..<4).contains(y)
                #expect(pixels[y * Self.side + x] == (inside ? [255, 0, 0, 255] : [0, 0, 0, 255]), "pixel \(x), \(y)")
            }
        }
    }

    @Test("A vertex deform moves the picture on the GPU before it is drawn")
    func deformMovesPicture() throws {
        var stack = try FrameStack()
        let pixels = try stack.draw([.setColour([0, 1, 0, 1]), picture(stack.scene.moved, [0, 0, 2, 2])])
        for y in 0..<Self.side {
            for x in 0..<Self.side {
                let inside = (3..<5).contains(x) && (0..<2).contains(y)
                #expect(pixels[y * Self.side + x] == (inside ? [0, 255, 0, 255] : [0, 0, 0, 255]), "pixel \(x), \(y)")
            }
        }
    }

    @Test("Vertex alpha blends over what the frame already holds, which carries over to the next frame")
    func blendsOverLastFrame() throws {
        var stack = try FrameStack()
        _ = try stack.draw([.setColour([0, 0, 1, 1]), picture(stack.scene.solid, [0, 0, 8, 8])])
        let pixels = try stack.draw([.setColour([1, 0, 0, 0.5]), picture(stack.scene.other, [0, 0, 8, 8])])
        // Alpha 0.5 is the byte 127: red 127/255 over blue × 128/255.
        for pixel in pixels {
            #expect(abs(Int(pixel.x) - 127) <= 1 && pixel.y == 0 && abs(Int(pixel.z) - 128) <= 1, "\(pixel)")
        }
    }

    @Test("An image picture shows its texels where they fall, with its texture coordinates")
    func imageTexels() throws {
        var stack = try FrameStack()
        let pixels = try stack.draw([.setColour([1, 1, 1, 1]), picture(stack.scene.pair, [0, 0, 8, 8])])
        // Linear filtering clamped to the edge: the outer columns are the texels themselves. The texels' centres fall
        // between columns 1 and 2 and between 5 and 6, so column 2 is 7/8 red and column 3 is 5/8. (With `map`,
        // GL_REPEAT, the outer columns would mix in the opposite texel.)
        for y in 0..<Self.side {
            #expect(pixels[y * Self.side] == [255, 0, 0, 255])
            #expect(pixels[y * Self.side + 7] == [0, 255, 0, 255])
        }
        #expect(pixels[1] == [255, 0, 0, 255])
        for (column, red) in [(2, 223), (3, 159)] {
            let pixel = pixels[column]
            #expect(abs(Int(pixel.x) - red) <= 1 && abs(Int(pixel.y) - (255 - red)) <= 1, "column \(column): \(pixel)")
        }
        let flipped = try stack.draw([
            .stretchPicture(
                StretchPicture(material: stack.scene.pair, rectangle: [0, 0, 8, 8], textureCoordinates: [1, 0, 0, 1]))
        ])
        #expect(flipped[0] == [0, 255, 0, 255] && flipped[7] == [255, 0, 0, 255])
    }

    @Test("Many batches and a frame without pictures draw without a fault")
    func manyBatches() throws {
        var stack = try FrameStack()
        var commands: [RenderCommand] = [.setColour([0, 1, 0, 1])]
        for index in 0..<600 {
            commands.append(picture(index % 3 == 0 ? stack.scene.other : stack.scene.solid, [0, 0, 8, 8]))
        }
        #expect(try stack.draw(commands).allSatisfy { $0 == [0, 255, 0, 255] })
        #expect(try stack.draw([]).allSatisfy { $0 == [0, 255, 0, 255] })
        #expect(stack.renderer.statistics.framesDrawn == 2)
    }
}
