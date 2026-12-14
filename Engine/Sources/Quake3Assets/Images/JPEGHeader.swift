// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// One colour component of a JPEG image (`jpeg_component_info`, `jpeglib.h`).
///
/// ``JPEGHeader`` makes one for each from the frame header, and the scan header adds the tables. Brightness is
/// usually stored in full and the two colour components at half the size each way.
struct JPEGComponent: Sendable {
    /// The number the file calls the component by.
    let identifier: UInt8

    /// How many blocks the component has across one unit of the scan, 1 to 4.
    let horizontalSampling: Int

    /// How many blocks the component has down one unit of the scan, 1 to 4.
    let verticalSampling: Int

    /// The number of the component's quantization table, 0 to 3.
    let quantizationTable: Int

    /// The number of the Huffman table for the blocks' averages, 0 to 3.
    var averageTable = 0

    /// The number of the Huffman table for the rest of the blocks, 0 to 3.
    var detailTable = 0
}

/// Everything before the packed pixels of a JPEG file (`jdmarker.c`).
///
/// A file is a chain of segments, each `FF`, a kind and a length. ``JPEGImage`` reads them with this up to the
/// first scan, and then decodes the scan itself. Files of a kind that the port of `jpeg-6` doesn't cover have
/// ``isBaseline`` `false`.
struct JPEGHeader: Sendable {
    /// The place of each coefficient in its block, in the order the file has them (`jpeg_natural_order`).
    static let zigzag: [Int] = [
        0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14,
        21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60,
        61, 54, 47, 55, 62, 63,
    ]

    /// The number of pixels in a row.
    private(set) var width = 0

    /// The number of rows.
    private(set) var height = 0

    /// The components: one for a grey image, three for a colour image.
    private(set) var components: [JPEGComponent] = []

    /// The quantization tables by number, each of 64 factors in the order of a block's rows.
    private(set) var quantizationTables: [[Int32]?] = [nil, nil, nil, nil]

    /// The Huffman tables for the blocks' averages, by number.
    private(set) var averageTables: [JPEGHuffmanTable?] = [nil, nil, nil, nil]

    /// The Huffman tables for the rest of the blocks, by number.
    private(set) var detailTables: [JPEGHuffmanTable?] = [nil, nil, nil, nil]

    /// The number of units between restart markers, or 0 when there are none.
    private(set) var restartInterval = 0

    /// A Boolean value that indicates whether this is the plain kind: 8 bits, sequential, with one or three
    /// components in a single scan.
    private(set) var isBaseline = true

    /// A Boolean value that indicates whether a `JFIF` segment says that the colours are brightness and two
    /// differences.
    private var hasJFIFMarker = false

    /// The colour transform of an `Adobe` segment, 0 for none, or `nil` without the segment.
    private var adobeTransform: UInt8?

    /// Reads the segments up to the first scan's data.
    ///
    /// - Parameter reader: The reader at the start of the file, left at the scan's first byte.
    /// - Throws: `MalformedDataError` when the file isn't a JPEG, ends too soon or has a bad table.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        let start = reader
        guard try reader.read(UInt16.self) == 0xD8FF else { throw start.malformed("not a JPEG: no FF D8") }
        while true {
            let segmentStart = reader
            guard try reader.read(UInt8.self) == 0xFF else { throw segmentStart.malformed("expected a JPEG marker") }
            var marker = try reader.read(UInt8.self)
            while marker == 0xFF { marker = try reader.read(UInt8.self) }
            let length = try reader.readBigEndian()
            guard length >= 2, length - 2 <= reader.remaining else {
                throw segmentStart.malformed("a JPEG segment of \(length) bytes")
            }
            var segment = try reader.section(
                "JPEG segment \(String(marker, radix: 16))", at: reader.offset, count: length - 2)
            try reader.skip(length - 2)
            if marker == 0xDA {
                try readScanHeader(from: &segment)
                return
            }
            try readSegment(marker, from: &segment)
        }
    }

    /// A Boolean value that indicates whether the three components are brightness and two differences
    /// (`default_decompress_parms`, `jdapimin.c`).
    var hasBrightnessAndDifferences: Bool {
        if hasJFIFMarker { return true }
        if let adobeTransform { return adobeTransform != 0 }
        return components.map(\.identifier) != "RGB".utf8.map { $0 }
    }

    /// Reads one segment.
    ///
    /// - Parameters:
    ///   - marker: The segment's kind.
    ///   - segment: The reader at the segment's data, which can read only that.
    /// - Throws: `MalformedDataError` when the segment is bad.
    private mutating func readSegment(_ marker: UInt8, from segment: inout BinaryReader) throws(MalformedDataError) {
        switch marker {
        case 0xC0, 0xC1: try readFrameHeader(from: &segment)
        case 0xC4: try readHuffmanTables(from: &segment)
        // The other kinds of frame: progressive, lossless and arithmetic.
        case 0xC2, 0xC3, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF:
            isBaseline = false
            try readFrameHeader(from: &segment)
        case 0xDB: try readQuantizationTables(from: &segment)
        case 0xDD: restartInterval = try segment.readBigEndian()
        case 0xE0 where segment.remaining >= 5: hasJFIFMarker = try segment.readText(width: 5) == "JFIF"
        case 0xEE where segment.remaining >= 12:
            guard try segment.readBytes(5).elementsEqual("Adobe".utf8) else { return }
            try segment.skip(6)
            adobeTransform = try segment.read(UInt8.self)
        default: break
        }
    }

    /// Reads the size and the components (`get_sof`).
    ///
    /// - Parameter segment: The reader at the segment's data.
    /// - Throws: `MalformedDataError` when the image has no pixels or a component's sampling is bad.
    private mutating func readFrameHeader(from segment: inout BinaryReader) throws(MalformedDataError) {
        let start = segment
        guard components.isEmpty else { throw start.malformed("two JPEG frames") }
        if try segment.read(UInt8.self) != 8 { isBaseline = false }
        height = try segment.readBigEndian()
        width = try segment.readBigEndian()
        guard width > 0, height > 0 else { throw start.malformed("\(width) by \(height) pixels") }
        let count = try segment.read(UInt8.self)
        guard count > 0 else { throw start.malformed("no JPEG components") }
        if count != 1, count != 3 { isBaseline = false }
        for _ in 0..<count {
            let identifier = try segment.read(UInt8.self)
            let sampling = try segment.read(UInt8.self)
            let table = Int(try segment.read(UInt8.self))
            let (across, down) = (Int(sampling >> 4), Int(sampling & 15))
            guard (1...4).contains(across), (1...4).contains(down), table < 4 else {
                throw segment.malformed("JPEG sampling \(across) by \(down) with table \(table)")
            }
            components.append(
                JPEGComponent(
                    identifier: identifier, horizontalSampling: across, verticalSampling: down,
                    quantizationTable: table))
        }
        // A size that other components' sizes don't divide would need a filter id doesn't have either.
        let (widest, tallest) = largestSampling
        guard
            components.allSatisfy({ widest % $0.horizontalSampling == 0 && tallest % $0.verticalSampling == 0 })
        else { throw start.malformed("JPEG components of sizes that don't divide each other") }
    }

    /// The largest sampling of any component across and down, which is the size of the scan's unit in blocks.
    var largestSampling: (across: Int, down: Int) {
        (components.map(\.horizontalSampling).max() ?? 1, components.map(\.verticalSampling).max() ?? 1)
    }

    /// Reads quantization tables (`get_dqt`).
    ///
    /// - Parameter segment: The reader at the segment's data.
    /// - Throws: `MalformedDataError` when a table's number is bad or it is cut short.
    private mutating func readQuantizationTables(from segment: inout BinaryReader) throws(MalformedDataError) {
        while !segment.isAtEnd {
            let start = segment
            let kind = try segment.read(UInt8.self)
            guard kind & 15 < 4 else { throw start.malformed("JPEG quantization table \(kind & 15)") }
            var table = [Int32](repeating: 0, count: 64)
            for place in Self.zigzag {
                table[place] =
                    kind >> 4 == 0
                    ? Int32(try segment.read(UInt8.self)) : Int32(try segment.readBigEndian())
            }
            quantizationTables[Int(kind & 15)] = table
        }
    }

    /// Reads Huffman tables (`get_dht`).
    ///
    /// - Parameter segment: The reader at the segment's data.
    /// - Throws: `MalformedDataError` when a table's number or its codes are bad.
    private mutating func readHuffmanTables(from segment: inout BinaryReader) throws(MalformedDataError) {
        while !segment.isAtEnd {
            let start = segment
            let kind = try segment.read(UInt8.self)
            guard kind & 15 < 4, kind >> 4 < 2 else { throw start.malformed("JPEG Huffman table \(kind)") }
            let counts = try segment.readBytes(16).map(Int.init)
            let symbols = try segment.readBytes(counts.reduce(0, +))
            guard let table = JPEGHuffmanTable(counts: counts, symbols: symbols) else {
                throw start.malformed("a JPEG Huffman table has too many codes")
            }
            if kind >> 4 == 0 { averageTables[Int(kind & 15)] = table } else { detailTables[Int(kind & 15)] = table }
        }
    }

    /// Reads which tables each component uses (`get_sos`).
    ///
    /// - Parameter segment: The reader at the segment's data.
    /// - Throws: `MalformedDataError` when there is no frame yet or a component is unknown.
    private mutating func readScanHeader(from segment: inout BinaryReader) throws(MalformedDataError) {
        let start = segment
        guard !components.isEmpty else { throw start.malformed("a JPEG scan before its frame") }
        let count = Int(try segment.read(UInt8.self))
        // Components in scans of their own are sequential too, but `JPEGImage` reads one scan.
        if count != components.count { isBaseline = false }
        for _ in 0..<count {
            let identifier = try segment.read(UInt8.self)
            let tables = try segment.read(UInt8.self)
            guard let index = components.firstIndex(where: { $0.identifier == identifier }), tables >> 4 < 4,
                tables & 15 < 4
            else { throw start.malformed("JPEG scan component \(identifier) with tables \(tables)") }
            components[index].averageTable = Int(tables >> 4)
            components[index].detailTable = Int(tables & 15)
        }
    }
}

extension BinaryReader {
    /// Reads a 16-bit number stored with its high byte first, as JPEG files do.
    ///
    /// - Returns: The number.
    /// - Throws: `MalformedDataError` when fewer than 2 bytes are left.
    fileprivate mutating func readBigEndian() throws(MalformedDataError) -> Int {
        Int(try read(UInt16.self).byteSwapped)
    }
}
