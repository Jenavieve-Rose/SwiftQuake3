// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The decoder of a JPEG image's one scan (`jdhuff.c`, `jdcoefct.c`).
///
/// The scan is a chain of units, each with a few 8 × 8 blocks of every component. ``JPEGImage`` makes one after
/// the header and calls ``decode()`` once.
struct JPEGScan {
    /// The tables and the sampling of one component, looked up once.
    private struct Source {
        /// The component.
        let component: JPEGComponent

        /// The factors its frequencies are multiplied by.
        let factors: [Float]

        /// The table for the blocks' averages.
        let averages: JPEGHuffmanTable

        /// The table for the rest of the blocks.
        let details: JPEGHuffmanTable
    }

    /// The file's header.
    private let header: JPEGHeader

    /// The reader at the scan's first byte, for error messages.
    private let start: BinaryReader

    /// The components in the order of the file.
    private let sources: [Source]

    /// The scan's bits.
    private var bits: JPEGBitReader

    /// The average of each component's last block, which the next one is counted from.
    private var averages: [Int32]

    /// Prepares to decode a scan.
    ///
    /// - Parameters:
    ///   - header: The file's header.
    ///   - reader: The reader at the scan's first byte.
    /// - Throws: `MalformedDataError` when a component's tables are missing.
    init(header: JPEGHeader, reader: BinaryReader) throws(MalformedDataError) {
        self.header = header
        start = reader
        var sources: [Source] = []
        for component in header.components {
            guard let factors = header.quantizationTables[component.quantizationTable],
                let averages = header.averageTables[component.averageTable],
                let details = header.detailTables[component.detailTable]
            else { throw reader.malformed("a JPEG component without its tables") }
            sources.append(
                Source(
                    component: component, factors: JPEGInverseDCT.factors(for: factors), averages: averages,
                    details: details))
        }
        self.sources = sources
        var rest = reader
        bits = JPEGBitReader(try rest.readBytes(rest.remaining))
        averages = [Int32](repeating: 0, count: sources.count)
    }

    /// Decodes every block.
    ///
    /// - Returns: The components' samples.
    /// - Throws: `MalformedDataError` when the data is damaged or ends too soon.
    mutating func decode() throws(MalformedDataError) -> [JPEGPlane] {
        // A component alone is stored block by block, whatever its sampling says.
        let isSingle = sources.count == 1
        let (widest, tallest) = isSingle ? (1, 1) : header.largestSampling
        let unitsAcross = (header.width + widest * 8 - 1) / (widest * 8)
        let unitsDown = (header.height + tallest * 8 - 1) / (tallest * 8)
        var planes: [JPEGPlane] = sources.map { source in
            let across = isSingle ? 1 : source.component.horizontalSampling
            let down = isSingle ? 1 : source.component.verticalSampling
            let rowSize = unitsAcross * across * 8
            return JPEGPlane(
                usedWidth: (header.width * across + widest - 1) / widest,
                usedHeight: (header.height * down + tallest - 1) / tallest, rowSize: rowSize,
                samples: [UInt8](repeating: 0, count: rowSize * unitsDown * down * 8))
        }
        for unit in 0..<(unitsAcross * unitsDown) {
            if header.restartInterval > 0, unit > 0, unit.isMultiple(of: header.restartInterval) { try restart() }
            for index in sources.indices {
                let across = isSingle ? 1 : sources[index].component.horizontalSampling
                let down = isSingle ? 1 : sources[index].component.verticalSampling
                for block in 0..<(across * down) {
                    let row = unit / unitsAcross * down + block / across
                    let column = unit % unitsAcross * across + block % across
                    JPEGInverseDCT.transform(
                        try readBlock(of: index), into: &planes[index].samples,
                        at: (row * planes[index].rowSize + column) * 8,
                        rowSize: planes[index].rowSize)
                }
            }
        }
        return planes
    }

    /// Reads a block's frequencies (`decode_mcu`, `jdhuff.c`).
    ///
    /// - Parameter index: The component's position.
    /// - Returns: The frequencies, multiplied by the component's factors.
    /// - Throws: `MalformedDataError` when the bits are no code or have run out.
    private mutating func readBlock(of index: Int) throws(MalformedDataError) -> JPEGInverseDCT.Block {
        var block = JPEGInverseDCT.Block(repeating: .zero)
        guard let averageSize = bits.symbol(with: sources[index].averages), averageSize < 16 else { throw damaged() }
        averages[index] &+= bits.number(ofSize: Int(averageSize))
        // id stores frequencies in 16 bits.
        block[0][0] = Float(Int16(truncatingIfNeeded: averages[index])) * sources[index].factors[0]
        var position = 1
        while position < 64 {
            guard let symbol = bits.symbol(with: sources[index].details) else { throw damaged() }
            let size = Int(symbol & 15)
            let zeros = Int(symbol >> 4)
            if size == 0 {
                // Fifteen zeros without a value means sixteen; anything else ends the block.
                if zeros != 15 { break }
                position += 16
                continue
            }
            position += zeros
            let value = bits.number(ofSize: size)
            guard position < 64 else { throw damaged() }
            let place = JPEGHeader.zigzag[position]
            block[place / 8][place % 8] = Float(Int16(truncatingIfNeeded: value)) * sources[index].factors[place]
            position += 1
        }
        if bits.isPastEnd { throw damaged() }
        return block
    }

    /// Moves past a restart marker, after which every average is counted from zero again.
    ///
    /// - Throws: `MalformedDataError` when there is no marker here.
    private mutating func restart() throws(MalformedDataError) {
        guard bits.restart() else { throw damaged() }
        for index in averages.indices { averages[index] = 0 }
    }

    /// Returns an error for the place the bits have been read to.
    ///
    /// - Returns: The error, ready to throw.
    private func damaged() -> MalformedDataError {
        start.malformed("damaged JPEG data", at: min(bits.offset, start.remaining))
    }
}
