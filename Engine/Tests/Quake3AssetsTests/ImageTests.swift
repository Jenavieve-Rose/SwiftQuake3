// SPDX-License-Identifier: GPL-2.0-or-later
import CoreGraphics
import Foundation
import ImageIO
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing
import UniformTypeIdentifiers

/// Tests of images that id's traces can't hold: exact pixels by hand, damage, and the JPEG kinds id can't read (T3.3).
@Suite("Images")
struct ImageTests {
    /// Returns a TGA file.
    ///
    /// - Parameters:
    ///   - type: The kind: 2 for colour, 3 for grey, 10 for packed colour.
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    ///   - bits: The bits of a pixel.
    ///   - data: What follows the header.
    /// - Returns: The file's bytes.
    private func targa(type: UInt8, width: UInt16, height: UInt16, bits: UInt8, data: [UInt8]) -> [UInt8] {
        var builder = ByteBuilder()
        builder.append(bytes: [0, 0, type] + [UInt8](repeating: 0, count: 9))
        builder.append(width)
        builder.append(height)
        builder.append(bytes: [bits, 0] + data)
        return [UInt8](builder.data)
    }

    @Test("A TGA starts at its bottom row and stores blue first")
    func rowOrder() throws {
        let file = targa(type: 2, width: 1, height: 2, bits: 24, data: [1, 2, 3, 4, 5, 6])
        let image = try TargaImage(contents: file, file: "a.tga").image
        #expect(image.pixels == [6, 5, 4, 255, 3, 2, 1, 255])
        let clear = targa(type: 2, width: 1, height: 1, bits: 32, data: [1, 2, 3, 4])
        #expect(try TargaImage(contents: clear, file: "a.tga").image.pixels == [3, 2, 1, 4])
        let grey = targa(type: 3, width: 2, height: 1, bits: 8, data: [9, 8])
        #expect(try TargaImage(contents: grey, file: "a.tga").image.pixels == [9, 9, 9, 255, 8, 8, 8, 255])
    }

    @Test("A packet of a packed TGA goes on into the next row")
    func packetAcrossRows() throws {
        // Three equal pixels, then three of their own, in rows of two.
        let data: [UInt8] = [0x82, 1, 2, 3, 0x02, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        let image = try TargaImage(
            contents: targa(type: 10, width: 2, height: 3, bits: 24, data: data), file: "a.tga"
        ).image
        let expected: [[UInt8]] = [[9, 8, 7], [12, 11, 10], [3, 2, 1], [6, 5, 4], [3, 2, 1], [3, 2, 1]]
        #expect(image.pixels == expected.flatMap { $0 + [255] })
    }

    @Test("A cut or impossible TGA is refused with its file's name")
    func damagedTarga() {
        let whole = targa(type: 2, width: 2, height: 2, bits: 24, data: [UInt8](repeating: 7, count: 12))
        for count in whole.indices {
            #expect(throws: MalformedDataError.self) {
                try TargaImage(contents: Array(whole.prefix(count)), file: "cut.tga")
            }
        }
        // A size the file can't fill is refused before anything is reserved for it.
        for file in [
            targa(type: 2, width: 65535, height: 65535, bits: 32, data: [0]),
            targa(type: 10, width: 65535, height: 65535, bits: 32, data: [0xFF, 1, 2, 3, 4]),
            targa(type: 2, width: 0, height: 4, bits: 24, data: []),
            targa(type: 1, width: 1, height: 1, bits: 24, data: [1, 2, 3]),
        ] {
            let error = #expect(throws: MalformedDataError.self) { try TargaImage(contents: file, file: "big.tga") }
            #expect(error?.file == "big.tga")
        }
    }

    /// Returns a smooth pattern as a JPEG file made by ImageIO.
    ///
    /// - Parameters:
    ///   - isGrey: Whether the file has only brightness.
    ///   - isProgressive: Whether the file gets finer with each of several scans, which id's decoder can't read.
    /// - Returns: The pattern as the port decodes it from a TGA, and the JPEG file.
    /// - Throws: An expectation's error when ImageIO refuses.
    private func pattern(isGrey: Bool, isProgressive: Bool) throws -> (image: ImageData, file: [UInt8]) {
        var pixels: [UInt8] = []
        for index in 0..<(32 * 24) {
            let pixel: [UInt8] = [UInt8(index % 32 * 8), UInt8(index / 32 * 10), 128]
            pixels += pixel.prefix(isGrey ? 1 : 3)
        }
        let original = targa(type: isGrey ? 3 : 2, width: 32, height: 24, bits: isGrey ? 8 : 24, data: pixels)
        let source = try #require(CGImageSourceCreateWithData(Data(original) as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 1.0,
            kCGImagePropertyJFIFDictionary: [kCGImagePropertyJFIFIsProgressive: isProgressive],
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return (try TargaImage(contents: original, file: "a.tga").image, [UInt8](data as Data))
    }

    @Test("Grey and progressive JPEGs decode too", arguments: [false, true], [false, true])
    func otherJPEGs(isGrey: Bool, isProgressive: Bool) throws {
        let (original, file) = try pattern(isGrey: isGrey, isProgressive: isProgressive)
        // The marker FF C2 starts a progressive frame, FF C0 a plain one.
        let frameMarker: UInt8 = isProgressive ? 0xC2 : 0xC0
        #expect(file.indices.dropLast().contains { file[$0] == 0xFF && file[$0 + 1] == frameMarker })
        let image = try JPEGImage(contents: file, file: "a.jpg").image
        try #require(image.width == 32 && image.height == 24 && image.pixels.count == 32 * 24 * 4)
        let differences = zip(image.pixels, original.pixels).map { abs(Int($0) - Int($1)) }
        #expect(differences.max() ?? 255 <= 6)
        if isGrey { #expect(image.pixels[0] == image.pixels[1] && image.pixels[1] == image.pixels[2]) }
    }

    @Test("A cut or damaged JPEG can't crash the decoder, and a file without pixels is refused")
    func damagedJPEG() throws {
        let file = try pattern(isGrey: false, isProgressive: false).file
        // Every fifth byte, because each try decodes a whole picture.
        for position in stride(from: 0, to: file.count, by: 5) {
            _ = try? JPEGImage(contents: Array(file.prefix(position)), file: "cut.jpg")
            for value in [0x00, 0x11, 0xFF] as [UInt8] {
                var damaged = file
                damaged[position] = value
                _ = try? JPEGImage(contents: damaged, file: "bad.jpg")
            }
        }
        // The height and the width are the numbers five bytes after the frame's marker.
        let frame = try #require(file.indices.dropLast().first { file[$0] == 0xFF && file[$0 + 1] == 0xC0 })
        for side in [frame + 5, frame + 7] {
            var flat = file
            flat.replaceSubrange(side..<(side + 2), with: [0, 0])
            #expect(throws: MalformedDataError.self) { try JPEGImage(contents: flat, file: "flat.jpg") }
        }
        for contents in [[], [0xFF], [0xFF, 0xD8], [0xFF, 0xD8, 0xFF, 0xD9], Array("GIF89a".utf8)] as [[UInt8]] {
            let error = #expect(throws: MalformedDataError.self) { try JPEGImage(contents: contents, file: "no.jpg") }
            #expect(error?.file == "no.jpg")
        }
    }
}
