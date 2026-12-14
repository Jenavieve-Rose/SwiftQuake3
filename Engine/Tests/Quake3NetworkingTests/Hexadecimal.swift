// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// The captures' ways of writing bytes and lists of numbers.
extension [UInt8] {
    /// Creates bytes from pairs of hexadecimal digits.
    ///
    /// - Parameter text: The digits.
    init(hexadecimal text: String) {
        let digits = text.utf8.map { UInt8(Character(Unicode.Scalar($0)).hexDigitValue ?? 0) }
        self = stride(from: 0, to: digits.count - 1, by: 2).map { digits[$0] << 4 | digits[$0 + 1] }
    }

    /// The bytes as pairs of lower-case hexadecimal digits.
    var hexadecimal: String {
        let digits: [UInt8] = Array("0123456789abcdef".utf8)
        return String(gameBytes: flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] })
    }

    /// The CRC-32 as captures write it.
    var checksum: String {
        var checksum = CRC32()
        checksum.update(with: self)
        return checksum.value.eightHexadecimalDigits
    }

    /// Creates the body that a capture's script made up from a size and a seed.
    ///
    /// - Parameters:
    ///   - count: The number of bytes.
    ///   - seed: What tells one body from another.
    init(patternOf count: Int, seed: Int) {
        self = (0..<count).map { UInt8(truncatingIfNeeded: $0 * 31 + ($0 >> 7) + seed) }
    }
}

extension String {
    /// The integers of a list separated by spaces.
    var integers: [Int] { split(separator: " ").compactMap { Int($0) } }
}
