// SPDX-License-Identifier: GPL-2.0-or-later

/// The compression of a connection request (`Huff_Compress` and `Huff_Decompress`, `huffman.c`).
///
/// Only the `connect` packet uses it: its user information would otherwise be too long for some networks. The
/// result is two bytes with the original size, the high one first, then the codes of a ``HuffmanTree`` that starts
/// empty. It has no cases because it is never instantiated.
///
/// ```swift
/// let packed = AdaptiveCompression.compress(Array("\"\\name\\Player\"".utf8))
/// AdaptiveCompression.expand(packed, limit: 1024)  // the same bytes again
/// ```
enum AdaptiveCompression {
    /// Returns bytes in compressed form (`Huff_Compress`).
    ///
    /// - Parameter bytes: The bytes, fewer than 65,536.
    /// - Returns: The size and the codes, or nothing for no bytes. The last byte can be an unused zero, which id
    ///   also sends.
    static func compress(_ bytes: [UInt8]) -> [UInt8] {
        guard !bytes.isEmpty else { return [] }
        var buffer = BitBuffer()
        buffer.append(wholeBytes: [UInt8(truncatingIfNeeded: bytes.count >> 8), UInt8(truncatingIfNeeded: bytes.count)])
        var tree = HuffmanTree()
        for byte in bytes {
            if let code = tree.code(for: byte) {
                for bit in code { buffer.append(bit) }
            } else {
                for bit in tree.code(for: nil) ?? [] { buffer.append(bit) }
                for place in (0..<8).reversed() { buffer.append(byte >> UInt8(place) & 1 == 1) }
            }
            tree.add(byte)
        }
        // id counts one byte more than it has started, so a message that ends with a whole byte gets a spare one.
        let size = (buffer.bitCount + 8) >> 3
        return buffer.bytes + repeatElement(0, count: size - buffer.bytes.count)
    }

    /// Returns the bytes that were compressed (`Huff_Decompress`).
    ///
    /// The data comes from anyone who can send a packet, so one that ends early gives what there was of it, where id
    /// reads on past the packet.
    ///
    /// - Parameters:
    ///   - bytes: The compressed form.
    ///   - limit: The most bytes to return, whatever size the data says it has.
    /// - Returns: The bytes.
    static func expand(_ bytes: [UInt8], limit: Int) -> [UInt8] {
        guard bytes.count >= 2 else { return [] }
        let size = min(Int(bytes[0]) << 8 | Int(bytes[1]), limit)
        var source = BitSource(bytes, position: 16)
        var tree = HuffmanTree()
        var expanded: [UInt8] = []
        while expanded.count < size, let byte = nextByte(from: &source, tree: tree) {
            expanded.append(byte)
            tree.add(byte)
        }
        return expanded
    }

    /// Reads one byte's code, or the eight bits after the escape.
    ///
    /// - Parameters:
    ///   - source: The compressed data.
    ///   - tree: The tree as it was when the byte was sent.
    /// - Returns: The byte, or `nil` when the data ends first.
    private static func nextByte(from source: inout BitSource, tree: HuffmanTree) -> UInt8? {
        var node = tree.root
        while case .branch(let left, let right) = tree.content(of: node) {
            guard let bit = source.next() else { return nil }
            node = bit ? right : left
        }
        if case .byte(let byte) = tree.content(of: node) { return byte }
        var byte: UInt8 = 0
        for _ in 0..<8 {
            guard let bit = source.next() else { return nil }
            byte = byte << 1 | (bit ? 1 : 0)
        }
        return byte
    }
}
