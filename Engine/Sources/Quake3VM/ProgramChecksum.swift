// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit

/// The checksum that tells one `.qvm` file from another.
///
/// It has no cases because it is never instantiated.
///
/// ```swift
/// ProgramChecksum.sha256(of: [])  // "e3b0c44298fc1c14…"
/// ```
enum ProgramChecksum {
    /// Returns the SHA-256 of some bytes.
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: 64 lower-case hexadecimal digits.
    static func sha256(of bytes: [UInt8]) -> String {
        SHA256.hash(data: bytes).map { byte in
            let digits = String(byte, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
    }
}
