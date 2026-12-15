// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Films' frames drawn on the GPU (chunk 9.6): `RE_StretchRaw` shows the frame's texels, a frame that isn't dirty
/// keeps the last one, and a frame copied between two pictures reaches only the passes after it.
@Suite("Cinematic drawing", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct CinematicDrawTests {
    /// Returns a 2 × 2 frame: red, green on top; blue, white below.
    ///
    /// - Parameters:
    ///   - client: The film.
    ///   - isDirty: Whether the pixels are new.
    /// - Returns: The frame.
    private func quarters(client: Int = 0, isDirty: Bool = true) -> CinematicFrame {
        CinematicFrame(
            columns: 2, rows: 2,
            pixels: [255, 0, 0, 0, 0, 255, 0, 0, 0, 0, 255, 0, 255, 255, 255, 0], client: client, isDirty: isDirty)
    }

    /// Returns a 2 × 2 frame of one colour.
    ///
    /// - Parameters:
    ///   - rgb: The colour.
    ///   - isDirty: Whether the pixels are new.
    /// - Returns: The frame.
    private func solid(_ rgb: SIMD3<UInt8>, isDirty: Bool = true) -> CinematicFrame {
        CinematicFrame(
            columns: 2, rows: 2, pixels: Array(repeating: [rgb.x, rgb.y, rgb.z, 0], count: 4).flatMap(\.self),
            client: 0, isDirty: isDirty)
    }

    @Test("A raw frame fills its rectangle with its filtered texels, opaque whatever the fourth byte")
    func rawFrame() throws {
        var stack = try FrameStack()
        let frame = quarters()
        let pixels = try stack.draw([.stretchRaw(rectangle: [0, 0, 8, 8], frame: frame)])
        let side = FrameStack.side
        for y in 0..<side {
            for x in 0..<side {
                let expected = Self.filtered(frame, at: SIMD2(x, y), side: side)
                let pixel = SIMD4<Int>(truncatingIfNeeded: pixels[y * side + x])
                #expect(pixel.w == 255)
                let difference = SIMD3(pixel.x, pixel.y, pixel.z) &- expected
                #expect(difference.max() <= 1 && difference.min() >= -1, "pixel \(x), \(y): \(pixel), not \(expected)")
            }
        }
    }

    /// Returns what linear filtering gives at a pixel of a raw frame stretched over a square from the origin.
    ///
    /// The quad's corners have texture coordinates half a texel inside the frame, so the texels' centres fall on
    /// the corners and a pixel's centre maps linearly between them.
    ///
    /// - Parameters:
    ///   - frame: The frame.
    ///   - pixel: The pixel's column and row.
    ///   - side: The square's side in pixels.
    /// - Returns: Red, green and blue, rounded to bytes.
    private static func filtered(_ frame: CinematicFrame, at pixel: SIMD2<Int>, side: Int) -> SIMD3<Int> {
        let size = SIMD2(Double(frame.columns), Double(frame.rows))
        let fraction = (SIMD2(Double(pixel.x), Double(pixel.y)) + 0.5) / Double(side)
        // Texel space: 0 is the first texel's centre, size − 1 the last's.
        let place = fraction * (size - 1)
        let low = SIMD2(Int(place.x.rounded(.down)), Int(place.y.rounded(.down)))
        let high = SIMD2(min(low.x + 1, frame.columns - 1), min(low.y + 1, frame.rows - 1))
        let weight = place - SIMD2(Double(low.x), Double(low.y))
        func texel(_ column: Int, _ row: Int) -> SIMD3<Double> {
            let start = (row * frame.columns + column) * 4
            return SIMD3(Double(frame.pixels[start]), Double(frame.pixels[start + 1]), Double(frame.pixels[start + 2]))
        }
        let top = texel(low.x, low.y) * (1 - weight.x) + texel(high.x, low.y) * weight.x
        let bottom = texel(low.x, high.y) * (1 - weight.x) + texel(high.x, high.y) * weight.x
        let value = top * (1 - weight.y) + bottom * weight.y
        return SIMD3(Int(value.x.rounded()), Int(value.y.rounded()), Int(value.z.rounded()))
    }

    @Test("A frame that isn't dirty keeps the texels already copied")
    func cleanFrameKeepsTexels() throws {
        var stack = try FrameStack()
        _ = try stack.draw([.stretchRaw(rectangle: [0, 0, 8, 8], frame: solid([0, 255, 0]))])
        let pixels = try stack.draw([.stretchRaw(rectangle: [0, 0, 8, 8], frame: solid([255, 0, 0], isDirty: false))])
        #expect(pixels.allSatisfy { $0 == [0, 255, 0, 255] })
    }

    @Test("A frame copied between passes reaches only the passes after it, and a new size makes a new texture")
    func copiesBetweenPasses() throws {
        var stack = try FrameStack()
        let first = try stack.draw([
            .stretchRaw(rectangle: [0, 0, 4, 8], frame: solid([255, 0, 0])),
            .setColour([0, 0, 0, 0]),
            .stretchPicture(
                StretchPicture(
                    material: stack.scene.solid, rectangle: [0, 0, 1, 1], textureCoordinates: [0, 0, 1, 1])),
            .stretchRaw(rectangle: [4, 0, 4, 8], frame: solid([0, 0, 255])),
        ])
        #expect(first[0] == [255, 0, 0, 255] && first[1] == [255, 0, 0, 255] && first[7] == [0, 0, 255, 255])
        let bigger = CinematicFrame(
            columns: 4, rows: 4, pixels: Array(repeating: [0, 255, 0, 0], count: 16).flatMap(\.self), client: 0,
            isDirty: false)
        let second = try stack.draw([.stretchRaw(rectangle: [0, 0, 8, 8], frame: bigger)])
        #expect(second.allSatisfy { $0 == [0, 255, 0, 255] })
        #expect(stack.cache[stack.scene.registry.textures.builtIn.scratch[0]]?.width == 4)
    }
}
