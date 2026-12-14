// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import ImageIO
public import Quake3Foundation

/// A JPEG image (`LoadJPG`, `tr_image.c`, and the decoder of `jpeg-6`).
///
/// Every JPEG of the game is of the plain kind, and that kind is decoded here with `jpeg-6`'s own arithmetic, so
/// the pixels are id's. ImageIO blends the colour differences otherwise and is off by up to 73 of 255 on the
/// game's images. It decodes the rarer kinds, such as progressive files, that a player's own additions may have.
///
/// ```swift
/// let image = try JPEGImage(contents: bytes, file: "levelshots/q3dm1.jpg").image
/// ```
public struct JPEGImage: Equatable, Sendable {
    /// The largest number of pixels decoded, 4 times that of the largest texture a Mac's GPU takes.
    ///
    /// A short file can claim 65,535 pixels each way, which would reserve far more memory than it fills.
    private static let maximumPixelCount = 1 << 28

    /// The picture, always opaque.
    public let image: ImageData

    /// Decodes an image.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the file isn't a JPEG or is damaged.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        var reader = BinaryReader(contents, file: file)
        let header = try JPEGHeader(reading: &reader)
        guard header.isBaseline else {
            image = try Self.decodeWithImageIO(contents, reader: reader)
            return
        }
        // Every block takes at least two bits, so the file's size bounds the picture's.
        let blockCount = (header.width + 7) / 8 * ((header.height + 7) / 8)
        guard blockCount / 4 <= reader.remaining, header.width * header.height <= Self.maximumPixelCount else {
            throw reader.malformed("\(header.width) by \(header.height) pixels in \(reader.remaining) bytes")
        }
        var scan = try JPEGScan(header: header, reader: reader)
        let planes = try scan.decode()
        image = Self.picture(of: planes, header: header)
    }

    /// Puts the components together as pixels.
    ///
    /// - Parameters:
    ///   - planes: The components' samples, one or three.
    ///   - header: The file's header.
    /// - Returns: The picture.
    private static func picture(of planes: [JPEGPlane], header: JPEGHeader) -> ImageData {
        let (width, height) = (header.width, header.height)
        let (widest, tallest) = header.largestSampling
        let channels = zip(planes, header.components).map { plane, component in
            plane.enlarged(
                across: widest / component.horizontalSampling, down: tallest / component.verticalSampling,
                toWidth: width, height: height)
        }
        var pixels = [UInt8](repeating: 255, count: width * height * ImageData.bytesPerPixel)
        let isGrey = channels.count == 1
        let isConverted = !isGrey && header.hasBrightnessAndDifferences
        for index in 0..<(width * height) {
            var colour = SIMD3<Int32>(repeating: Int32(channels[0][index]))
            if isConverted {
                colour = Self.colour(
                    brightness: colour.x, blue: Int32(channels[1][index]) - 128, red: Int32(channels[2][index]) - 128)
            } else if !isGrey {
                colour.y = Int32(channels[1][index])
                colour.z = Int32(channels[2][index])
            }
            for channel in 0..<3 { pixels[index * 4 + channel] = UInt8(truncatingIfNeeded: colour[channel]) }
        }
        return ImageData(width: width, height: height, pixels: pixels)
    }

    /// Returns a colour from its brightness and differences (`ycc_rgb_convert`, `jdcolor.c`).
    ///
    /// The factors are 1.402, 1.772, 0.71414 and 0.34414 times 65,536.
    ///
    /// - Parameters:
    ///   - brightness: The brightness, 0 to 255.
    ///   - blue: The blue difference, −128 to 127.
    ///   - red: The red difference, −128 to 127.
    /// - Returns: Red, green and blue, each 0 to 255.
    private static func colour(brightness: Int32, blue: Int32, red: Int32) -> SIMD3<Int32> {
        let sum = SIMD3(
            brightness + (91881 * red + 32768) >> 16,
            brightness + (-22554 * blue - 46802 * red + 32768) >> 16,
            brightness + (116130 * blue + 32768) >> 16)
        return sum.clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255))
    }

    /// Decodes a file of a kind that the port of `jpeg-6` doesn't cover.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - reader: The file's reader, for error messages.
    /// - Returns: The picture.
    /// - Throws: `MalformedDataError` when ImageIO can't decode it either.
    private static func decodeWithImageIO(
        _ contents: [UInt8], reader: BinaryReader
    ) throws(MalformedDataError) -> ImageData {
        guard let source = CGImageSourceCreateWithData(Data(contents) as CFData, nil),
            let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil),
            // Before the pixels are asked for, because ImageIO makes room for them only then.
            decoded.width * decoded.height <= maximumPixelCount,
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete, let stored = decoded.dataProvider?.data,
            // Grey, or red, green and blue with or without a byte to spare.
            decoded.bitsPerComponent == 8, [8, 24, 32].contains(decoded.bitsPerPixel),
            decoded.colorSpace?.model != .cmyk
        else { throw reader.malformed("a JPEG of a kind that can't be decoded") }
        let bytes = [UInt8](stored as Data)
        let step = decoded.bitsPerPixel / 8
        guard bytes.count >= decoded.bytesPerRow * (decoded.height - 1) + decoded.width * step else {
            throw reader.malformed("a JPEG that ImageIO decoded only in part")
        }
        var pixels: [UInt8] = []
        pixels.reserveCapacity(decoded.width * decoded.height * ImageData.bytesPerPixel)
        for row in 0..<decoded.height {
            for column in 0..<decoded.width {
                let start = row * decoded.bytesPerRow + column * step
                let next = step == 1 ? 0 : 1
                pixels += [bytes[start], bytes[start + next], bytes[start + next * 2], 255]
            }
        }
        return ImageData(width: decoded.width, height: decoded.height, pixels: pixels)
    }
}
