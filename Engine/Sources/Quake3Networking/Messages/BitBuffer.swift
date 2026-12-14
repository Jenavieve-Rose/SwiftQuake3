// SPDX-License-Identifier: GPL-2.0-or-later

/// Bytes that are written a bit at a time, the lowest bit of each byte first (`huffman.c`).
///
/// ```swift
/// var buffer = BitBuffer()
/// buffer.append(true)
/// buffer.bytes  // [1]
/// ```
struct BitBuffer {
    /// The bytes so far, with zeros in the bits of the last that aren't written yet.
    private(set) var bytes: [UInt8] = []

    /// The number of bits written.
    private(set) var bitCount = 0

    /// Appends one bit (`Huff_putBit`).
    ///
    /// - Parameter bit: The bit.
    mutating func append(_ bit: Bool) {
        if bitCount & 7 == 0 { bytes.append(0) }
        if bit { bytes[bitCount >> 3] |= 1 << UInt8(bitCount & 7) }
        bitCount += 1
    }

    /// Appends the lowest bits of a number, the lowest first.
    ///
    /// - Parameters:
    ///   - bits: The number.
    ///   - count: How many of its bits to append, at most 32.
    mutating func append(_ bits: UInt32, count: Int) {
        var rest = bits
        for _ in 0..<count {
            append(rest & 1 == 1)
            rest >>= 1
        }
    }

    /// Appends whole bytes.
    ///
    /// - Parameter newBytes: The bytes. The bits so far must end with a whole byte.
    mutating func append(wholeBytes newBytes: some Collection<UInt8>) {
        bytes.append(contentsOf: newBytes)
        bitCount += newBytes.count * 8
    }
}

/// Bytes that are read a bit at a time, the lowest bit of each byte first (`huffman.c`).
///
/// ```swift
/// var source = BitSource([1])
/// source.next()  // true
/// ```
struct BitSource {
    /// The bytes.
    let bytes: [UInt8]

    /// The number of bits already read.
    var position: Int

    /// Creates a source.
    ///
    /// - Parameters:
    ///   - bytes: The bytes to read.
    ///   - position: The number of bits to pass over.
    init(_ bytes: [UInt8], position: Int = 0) {
        self.bytes = bytes
        self.position = position
    }

    /// Reads the next bit (`Huff_getBit`).
    ///
    /// - Returns: The bit, or `nil` when there is none left.
    mutating func next() -> Bool? {
        guard position >> 3 < bytes.count else { return nil }
        defer { position += 1 }
        return bytes[position >> 3] >> UInt8(position & 7) & 1 == 1
    }
}
