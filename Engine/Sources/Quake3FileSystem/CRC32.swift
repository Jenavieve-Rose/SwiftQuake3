// SPDX-License-Identifier: GPL-2.0-or-later

/// A running CRC-32, the checksum ZIP archives store for each file.
///
/// Feed it a file's contents in order, in pieces of any size, then compare ``value`` with the archive's.
///
/// ```swift
/// var checksum = CRC32()
/// checksum.update(with: Array("123456789".utf8))
/// checksum.value  // 0xCBF43926
/// ```
public struct CRC32: Equatable, Sendable {
    /// The remainder of each byte value, for the reversed polynomial 0xEDB88320.
    private static let remainders: [UInt32] = (0..<256).map { byte in
        (0..<8).reduce(UInt32(byte)) { remainder, _ in
            remainder & 1 == 1 ? (remainder >> 1) ^ 0xEDB8_8320 : remainder >> 1
        }
    }

    /// The inverted checksum of the bytes so far.
    private var state = UInt32.max

    /// Creates a checksum of no bytes.
    public init() {}

    /// The checksum of every byte so far, 0 when there is none.
    public var value: UInt32 { ~state }

    /// Adds the next bytes.
    ///
    /// ```swift
    /// checksum.update(with: piece)
    /// ```
    ///
    /// - Parameter bytes: The bytes that follow those already added.
    /// - Complexity: O(*n*), where *n* is the number of bytes.
    public mutating func update(with bytes: [UInt8]) {
        let remainders = Self.remainders
        var state = state
        for byte in bytes { state = remainders[Int(UInt8(truncatingIfNeeded: state) ^ byte)] ^ (state >> 8) }
        self.state = state
    }
}
