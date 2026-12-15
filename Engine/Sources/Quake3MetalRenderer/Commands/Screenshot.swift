// SPDX-License-Identifier: GPL-2.0-or-later
import CoreGraphics
import Foundation
import ImageIO
public import Quake3Foundation

/// The kind of file a screenshot makes.
public enum ScreenshotFormat: Hashable, Sendable {
    /// An uncompressed 24-bit TGA of the rectangle (`RB_TakeScreenshot`, `screenshot`).
    case targa

    /// A JPEG of quality 95 (`RB_TakeScreenshotJPEG`, `screenshotJPEG`).
    case jpeg

    /// A 128 × 128 TGA thumbnail of the whole frame for the menus (`R_LevelShot`, `screenshot levelshot`).
    case levelshot
}

/// A screenshot asked for: what to read and the file to make (`screenshotCommand_t`, `tr_local.h`).
///
/// ```swift
/// list.add(.screenshot(ScreenshotRequest(path: "screenshots/shot0000.tga", format: .targa)))
/// ```
public struct ScreenshotRequest: Equatable, Sendable {
    /// The file's path below the game's folders.
    public var path: String

    /// The kind of file.
    public var format: ScreenshotFormat

    /// Creates a request for the whole frame.
    ///
    /// - Parameters:
    ///   - path: The file's path below the game's folders.
    ///   - format: The kind of file.
    public init(path: String, format: ScreenshotFormat) {
        self.path = path
        self.format = format
    }
}

/// A frame read back for a screenshot, and the file id would have written from it.
///
/// ```swift
/// if let shot = try renderer.drawFrame(plan, encoder: encoder, textures: cache, registry: textures) {
///     try write(shot.file(gammaTable: mappings.gammaTable, overbrightBits: mappings.overbrightBits), to: shot.request.path)
/// }
/// ```
public struct Screenshot: Sendable {
    /// The request.
    public var request: ScreenshotRequest

    /// The frame's width in pixels.
    public var width: Int

    /// The frame's height in pixels.
    public var height: Int

    /// The frame's pixels: red, green, blue and alpha, rows top first, as the frame texture holds them before the
    /// final pass's gamma.
    public var pixels: [UInt8]

    /// Returns the file's bytes.
    ///
    /// id read the frame buffer before the display's gamma ramp, so it put the ramp into the file itself when it
    /// had overbright bits (`R_GammaCorrect`); the frame texture here holds the same values.
    ///
    /// - Parameters:
    ///   - gammaTable: The display's ramp (``ColorMappings/gammaTable``).
    ///   - overbrightBits: The overbright bits in use; the ramp is applied only when there are some.
    /// - Returns: The bytes of a TGA or JPEG file.
    /// - Throws: `EngineError.fatal` when ImageIO can't make the JPEG.
    public func file(gammaTable: [UInt8], overbrightBits: Int) throws(EngineError) -> [UInt8] {
        let correct = { (byte: UInt8) in overbrightBits > 0 ? gammaTable[Int(byte)] : byte }
        switch request.format {
        case .targa:
            // glReadPixels gives rows bottom first, which is a TGA's own order; the bytes go blue, green, red.
            var bytes = Self.targaHeader(width: width, height: height)
            bytes.reserveCapacity(bytes.count + width * height * 3)
            for row in (0..<height).reversed() {
                for column in 0..<width {
                    let start = (row * width + column) * 4
                    bytes += [correct(pixels[start + 2]), correct(pixels[start + 1]), correct(pixels[start])]
                }
            }
            return bytes
        case .levelshot:
            return levelshot(correct)
        case .jpeg:
            return try jpeg(correct)
        }
    }

    /// Returns a 128 × 128 thumbnail, each texel the average of a 4 × 3 block of the frame scaled to 512 × 384
    /// (`R_LevelShot`, `tr_init.c`).
    ///
    /// - Parameter correct: The gamma correction for a byte.
    /// - Returns: The bytes of the TGA file.
    private func levelshot(_ correct: (UInt8) -> UInt8) -> [UInt8] {
        var bytes = Self.targaHeader(width: 128, height: 128)
        let xScale = Float(width) / 512
        let yScale = Float(height) / 384
        for y in 0..<128 {
            for x in 0..<128 {
                var sum = SIMD3<Int>.zero
                for yy in 0..<3 {
                    for xx in 0..<4 {
                        // id's rows count from the bottom.
                        let row = height - 1 - Int(Float(y * 3 + yy) * yScale)
                        let start = (row * width + Int(Float(x * 4 + xx) * xScale)) * 4
                        sum &+= SIMD3(Int(pixels[start]), Int(pixels[start + 1]), Int(pixels[start + 2]))
                    }
                }
                bytes += [correct(UInt8(sum.z / 12)), correct(UInt8(sum.y / 12)), correct(UInt8(sum.x / 12))]
            }
        }
        return bytes
    }

    /// Returns the frame as a JPEG of quality 95 (`SaveJPG`, `jpeg-6`), made by ImageIO.
    ///
    /// - Parameter correct: The gamma correction for a byte.
    /// - Returns: The bytes of the JPEG file.
    /// - Throws: `EngineError.fatal` when ImageIO can't make it.
    private func jpeg(_ correct: (UInt8) -> UInt8) throws(EngineError) -> [UInt8] {
        var rgb: [UInt8] = []
        rgb.reserveCapacity(width * height * 3)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            rgb += [correct(pixels[index]), correct(pixels[index + 1]), correct(pixels[index + 2])]
        }
        let output = NSMutableData()
        guard let provider = CGDataProvider(data: Data(rgb) as CFData),
            let image = unsafe CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: width * 3,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent),
            let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil)
        else {
            throw EngineError.fatal("Couldn't make the JPEG for \(request.path)")
        }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw EngineError.fatal("Couldn't make the JPEG for \(request.path)")
        }
        return [UInt8](output as Data)
    }

    /// Returns the 18-byte header of an uncompressed 24-bit TGA, rows bottom first.
    ///
    /// - Parameters:
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    /// - Returns: The header.
    private static func targaHeader(width: Int, height: Int) -> [UInt8] {
        var header = [UInt8](repeating: 0, count: 18)
        header[2] = 2
        header[12] = UInt8(truncatingIfNeeded: width)
        header[13] = UInt8(truncatingIfNeeded: width >> 8)
        header[14] = UInt8(truncatingIfNeeded: height)
        header[15] = UInt8(truncatingIfNeeded: height >> 8)
        header[16] = 24
        return header
    }
}
