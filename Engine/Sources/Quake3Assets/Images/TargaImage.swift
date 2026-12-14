// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A Targa image (`LoadTGA`, `tr_image.c`).
///
/// The game uses three types of them: 2 (colour), 3 (grey) and 10 (colour, run-length packed), without a
/// colour map. Rows are always taken from the bottom up, as id does, even when the header says otherwise.
///
/// ```swift
/// let image = try TargaImage(contents: bytes, file: "gfx/2d/crosshaira.tga").image
/// ```
public struct TargaImage: Equatable, Sendable {
    /// The picture.
    public let image: ImageData

    /// A Boolean value that indicates whether the header says that rows go from the top down.
    ///
    /// id's renderer ignores that with a warning, so such a picture appears upside down.
    public let isMarkedTopDown: Bool

    /// Decodes an image.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the type or the size of a pixel isn't supported, when there are no
    ///   pixels, or when the file ends too soon.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        var reader = BinaryReader(contents, file: file)
        let header = try Header(reading: &reader)
        isMarkedTopDown = header.attributes & 0x20 != 0
        // The least the pixels can take: a packet of up to 128 pixels is one header byte and one pixel.
        let smallestSize =
            header.isPacked
            ? (header.width * header.height + 127) / 128 * (header.bytesPerPixel + 1)
            : header.width * header.height * header.bytesPerPixel
        guard smallestSize <= reader.remaining else {
            throw reader.malformed(
                "\(header.width) by \(header.height) pixels need \(smallestSize) bytes, \(reader.remaining) left")
        }
        var canvas = Canvas(width: header.width, height: header.height)
        if header.isPacked {
            try Self.unpack(from: &reader, bytesPerPixel: header.bytesPerPixel, onto: &canvas)
        } else {
            let source = try reader.readBytes(smallestSize)
            for start in stride(from: 0, to: source.count, by: header.bytesPerPixel) {
                canvas.append(Self.pixel(at: start, of: source, size: header.bytesPerPixel))
            }
        }
        image = ImageData(width: header.width, height: header.height, pixels: canvas.pixels)
    }

    /// Reads run-length packets until the picture is full.
    ///
    /// A packet goes on into the next row when it is longer than what is left of one. What is left of the last
    /// packet when the picture is full is dropped.
    ///
    /// - Parameters:
    ///   - reader: The reader at the first packet.
    ///   - bytesPerPixel: The size of a stored pixel, 3 or 4.
    ///   - canvas: The picture to fill.
    /// - Throws: `MalformedDataError` when the file ends first.
    private static func unpack(
        from reader: inout BinaryReader, bytesPerPixel: Int, onto canvas: inout Canvas
    ) throws(MalformedDataError) {
        while !canvas.isFull {
            let packet = try reader.read(UInt8.self)
            let count = min(Int(packet & 0x7F) + 1, canvas.remaining)
            let isRun = packet & 0x80 != 0
            let source = try reader.readBytes(isRun ? bytesPerPixel : count * bytesPerPixel)
            for index in 0..<count {
                canvas.append(pixel(at: isRun ? 0 : index * bytesPerPixel, of: source, size: bytesPerPixel))
            }
        }
    }

    /// Returns a stored pixel as red, green, blue and alpha.
    ///
    /// - Parameters:
    ///   - start: The position of the pixel's first byte.
    ///   - source: The stored pixels, each blue first.
    ///   - size: The size of a stored pixel: 1 for grey, 3 for colour, 4 for colour and alpha.
    /// - Returns: The pixel, opaque when it has no alpha.
    private static func pixel(at start: Int, of source: [UInt8], size: Int) -> SIMD4<UInt8> {
        if size == 1 { return SIMD4(source[start], source[start], source[start], 255) }
        return SIMD4(source[start + 2], source[start + 1], source[start], size == 4 ? source[start + 3] : 255)
    }
}

/// The part of a Targa file's header that matters (`TargaHeader`, `tr_local.h`).
///
/// ``TargaImage`` reads it first. Creating one refuses the files id refuses.
private struct Header {
    /// The number of pixels in a row.
    let width: Int

    /// The number of rows.
    let height: Int

    /// The size of a stored pixel: 1, 3 or 4.
    let bytesPerPixel: Int

    /// A Boolean value that indicates whether the pixels are in run-length packets.
    let isPacked: Bool

    /// The flags, of which 0x20 means that rows go from the top down.
    let attributes: UInt8

    /// Reads a header and the comment after it.
    ///
    /// - Parameter reader: The reader at the start of the file, left at the first pixel.
    /// - Throws: `MalformedDataError` when the file isn't of a supported kind or ends too soon.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        let start = reader
        let commentLength = Int(try reader.read(UInt8.self))
        let colourMapType = try reader.read(UInt8.self)
        let type = try reader.read(UInt8.self)
        guard [2, 3, 10].contains(type) else { throw start.malformed("TGA type \(type), not 2, 3 or 10") }
        guard colourMapType == 0 else { throw start.malformed("TGA colour maps are not supported") }
        try reader.skip(9)
        let sizeStart = reader
        width = Int(try reader.read(UInt16.self))
        height = Int(try reader.read(UInt16.self))
        let depth = try reader.read(UInt8.self)
        guard depth == 24 || depth == 32 || (depth == 8 && type == 3) else {
            throw sizeStart.malformed("\(depth) bits per pixel in TGA type \(type)")
        }
        guard width > 0, height > 0 else { throw sizeStart.malformed("\(width) by \(height) pixels") }
        bytesPerPixel = Int(depth) / 8
        isPacked = type == 10
        attributes = try reader.read(UInt8.self)
        try reader.skip(commentLength)
    }
}

/// A picture that is filled pixel by pixel from its bottom row up.
///
/// ``TargaImage`` fills one in file order, and ``pixels`` then has the top row first.
private struct Canvas {
    /// The size of a row in bytes.
    private let rowSize: Int

    /// The position of the next pixel's first byte, or a negative number when the picture is full.
    private var position: Int

    /// The position after the row being filled.
    private var rowEnd: Int

    /// The number of pixels still to fill.
    private(set) var remaining: Int

    /// The pixels, zero where nothing is filled in yet.
    private(set) var pixels: [UInt8]

    /// Creates an empty picture.
    ///
    /// - Parameters:
    ///   - width: The number of pixels in a row, at least 1.
    ///   - height: The number of rows, at least 1.
    init(width: Int, height: Int) {
        rowSize = width * ImageData.bytesPerPixel
        remaining = width * height
        pixels = [UInt8](repeating: 0, count: rowSize * height)
        rowEnd = pixels.count
        position = rowEnd - rowSize
    }

    /// A Boolean value that indicates whether every pixel is filled in.
    var isFull: Bool { remaining == 0 }

    /// Fills in the next pixel.
    ///
    /// The picture must not be full.
    ///
    /// - Parameter pixel: The pixel as red, green, blue and alpha.
    mutating func append(_ pixel: SIMD4<UInt8>) {
        for channel in 0..<ImageData.bytesPerPixel { pixels[position + channel] = pixel[channel] }
        position += ImageData.bytesPerPixel
        remaining -= 1
        if position == rowEnd {
            rowEnd -= rowSize
            position = rowEnd - rowSize
        }
    }
}
