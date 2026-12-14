// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A table that turns the bits of a JPEG scan into symbols (`D_DERIVED_TBL`, `jdhuff.c`).
///
/// Shorter codes stand for commoner symbols. ``JPEGHeader`` makes the tables and ``JPEGBitReader`` reads with
/// them. Codes of up to nine bits, nearly all of them, are found in one step.
struct JPEGHuffmanTable: Sendable {
    /// The number of bits looked at in one step.
    static let quickBits = 9

    /// For each value of the next ``quickBits`` bits, the code's length times 256 plus its symbol, or 0 when the
    /// code is longer.
    let quickCodes: [UInt16]

    /// The largest code of each length from 0 to 16, or −1 when there is none.
    let largestCodes: [Int32]

    /// For each length, what to add to a code to get the position of its symbol.
    let symbolOffsets: [Int32]

    /// The symbols, in the order of their codes.
    let symbols: [UInt8]

    /// Works out the codes from the number of codes of each length (`fix_huff_tbl`).
    ///
    /// The result is `nil` when there are more codes of some length than fit.
    ///
    /// - Parameters:
    ///   - counts: The number of codes of 1 to 16 bits.
    ///   - symbols: The symbols in the order of their codes, as many as `counts` adds up to.
    init?(counts: [Int], symbols: [UInt8]) {
        var quickCodes = [UInt16](repeating: 0, count: 1 << Self.quickBits)
        var largestCodes = [Int32](repeating: -1, count: 17)
        var symbolOffsets = [Int32](repeating: 0, count: 17)
        var code = 0
        var position = 0
        for (index, count) in counts.enumerated() {
            let length = index + 1
            guard code + count <= 1 << length else { return nil }
            symbolOffsets[length] = Int32(position - code)
            for _ in 0..<count {
                if length <= Self.quickBits {
                    let first = code << (Self.quickBits - length)
                    let entry = UInt16(length) << 8 | UInt16(symbols[position])
                    for value in first..<(first + 1 << (Self.quickBits - length)) { quickCodes[value] = entry }
                }
                code += 1
                position += 1
            }
            if count > 0 { largestCodes[length] = Int32(code - 1) }
            code <<= 1
        }
        self.quickCodes = quickCodes
        self.largestCodes = largestCodes
        self.symbolOffsets = symbolOffsets
        self.symbols = symbols
    }
}

/// A reader of the bits of a JPEG scan (`jdhuff.c`).
///
/// In a scan a byte of `FF` is followed by a zero, and any other byte after it is a marker, where the bits end.
/// ``JPEGImage`` reads the whole scan with one, and calls ``restart()`` at each restart marker.
struct JPEGBitReader {
    /// The scan's bytes, up to the end of the file.
    private let bytes: [UInt8]

    /// The position of the next byte to take.
    private var position = 0

    /// Bits taken from ``bytes`` and not used yet, the next one highest.
    private var bits: UInt64 = 0

    /// The number of bits in ``bits``, with the zeros added after the data's end.
    private var bitCount = 0

    /// The number of zeros added because the data has ended.
    private var addedBits = 0

    /// Creates a reader at the start of a scan.
    ///
    /// - Parameter bytes: The scan and whatever follows it.
    init(_ bytes: [UInt8]) { self.bytes = bytes }

    /// The number of bytes taken so far, which is at most eight more than have been used.
    var offset: Int { position }

    /// A Boolean value that indicates whether more bits have been used than the scan has.
    var isPastEnd: Bool { addedBits > bitCount }

    /// Reads a symbol (`HUFF_DECODE`).
    ///
    /// - Parameter table: The table for this place in the scan.
    /// - Returns: The symbol, or `nil` when the bits are no code of the table.
    mutating func symbol(with table: JPEGHuffmanTable) -> UInt8? {
        fill()
        let quick = table.quickCodes[Int(truncatingIfNeeded: bits >> UInt64(64 - JPEGHuffmanTable.quickBits))]
        if quick != 0 {
            use(Int(quick >> 8))
            return UInt8(truncatingIfNeeded: quick)
        }
        for length in (JPEGHuffmanTable.quickBits + 1)...16 {
            let code = Int32(truncatingIfNeeded: bits >> UInt64(64 - length))
            if code <= table.largestCodes[length] {
                use(length)
                return table.symbols[Int(code + table.symbolOffsets[length])]
            }
        }
        return nil
    }

    /// Reads a number whose size in bits is known (`HUFF_EXTEND`).
    ///
    /// The lower half of the numbers of a size are the negative ones.
    ///
    /// - Parameter size: The number of bits, 0 to 15.
    /// - Returns: The number, 0 for a size of 0.
    mutating func number(ofSize size: Int) -> Int32 {
        guard size > 0 else { return 0 }
        fill()
        let value = Int32(truncatingIfNeeded: bits >> UInt64(64 - size))
        use(size)
        return value < 1 << (size - 1) ? value - (1 << size) + 1 : value
    }

    /// Drops what is left of the current byte and moves past a restart marker (`process_restart`).
    ///
    /// - Returns: `true` if there was one at this place; otherwise, `false`.
    mutating func restart() -> Bool {
        // Taking bytes ahead stops at a marker, so if the marker is where it should be, only the filling of the
        // last byte is left over.
        guard bitCount - addedBits < 8, position + 1 < bytes.count, bytes[position] == 0xFF,
            (0xD0...0xD7).contains(bytes[position + 1])
        else { return false }
        position += 2
        (bits, bitCount, addedBits) = (0, 0, 0)
        return true
    }

    /// Takes bytes until at least 48 bits are waiting, or adds zeros once the scan has ended.
    private mutating func fill() {
        while bitCount <= 48 {
            var byte: UInt8 = 0
            if position < bytes.count, bytes[position] != 0xFF {
                byte = bytes[position]
                position += 1
            } else if position + 1 < bytes.count, bytes[position + 1] == 0 {
                byte = 0xFF
                position += 2
            } else {
                addedBits += 8
            }
            bits |= UInt64(byte) << UInt64(56 - bitCount)
            bitCount += 8
        }
    }

    /// Drops bits that have been read.
    ///
    /// - Parameter count: The number of bits, at most 16.
    private mutating func use(_ count: Int) {
        bits <<= UInt64(count)
        bitCount -= count
    }
}
